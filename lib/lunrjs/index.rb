# frozen_string_literal: true

require "json"

module Lunrjs
  # One search result: the document's ref, its score and what matched.
  Result = Struct.new(:ref, :score, :match_data) do
    # The result as lunr.js returns it: { "ref", "score", "matchData" => { "metadata" } }.
    def to_h
      { "ref" => ref, "score" => score, "matchData" => match_data.to_h }
    end
  end

  # A built index that can be searched and saved, like lunr.Index. Its JSON
  # is the same as JSON.stringify(idx) from lunr.js 2.3.9, so lunr.Index.load
  # can read it in the browser, and Index.load reads indexes made by lunr.js.
  class Index
    attr_reader :inverted_index, :field_vectors, :token_set, :fields, :pipeline

    def initialize(inverted_index:, field_vectors:, token_set:, fields:, pipeline:)
      @inverted_index = inverted_index
      @field_vectors = field_vectors
      @token_set = token_set
      @fields = fields
      @pipeline = pipeline
      @key_cache = {}.compare_by_identity
    end

    # Searches with lunr's query syntax and returns Results, best first.
    # Raises QueryParseError for a query it cannot parse.
    def search(query_string)
      query { |q| QueryParser.new(query_string, q).parse }
    end

    # Runs a query built in the block (see Query#term).
    def query
      q = Query.new(@fields)
      matching_fields = {}
      query_vectors = {}
      term_field_cache = {}
      required_matches = {}
      prohibited_matches = {}

      @fields.each { |f| query_vectors[f] = Vector.new }
      yield q

      q.clauses.each do |clause|
        clause_matches = LunrSet::EMPTY
        terms = clause.use_pipeline ? @pipeline.run_string(clause.term, { "fields" => clause.fields }) : [clause.term]

        terms.each do |term|
          clause.term = term
          expanded_terms = @token_set.intersect(TokenSet.from_clause(clause)).to_array

          if expanded_terms.empty? && clause.presence == Query::REQUIRED
            clause.fields.each { |f| required_matches[f] = LunrSet::EMPTY }
            break
          end

          expanded_terms.each do |expanded_term|
            posting = @inverted_index[expanded_term]
            term_index = posting["_index"]

            clause.fields.each do |field|
              field_posting = posting[field] || {}
              matching_refs = (@key_cache[field_posting] ||= Util.js_keys(field_posting).freeze)
              term_field = "#{expanded_term}/#{field}"
              matching_set = LunrSet.new(matching_refs)

              if clause.presence == Query::REQUIRED
                clause_matches = clause_matches.union(matching_set)
                required_matches[field] ||= LunrSet::COMPLETE
              end

              if clause.presence == Query::PROHIBITED
                prohibited_matches[field] ||= LunrSet::EMPTY
                prohibited_matches[field] = prohibited_matches[field].union(matching_set)
                next
              end

              query_vectors[field].upsert(term_index, clause.boost) { |a, b| a + b }
              next if term_field_cache[term_field]

              matching_refs.each do |doc_ref|
                field_ref = FieldRef.new(doc_ref, field).to_s
                metadata = field_posting[doc_ref]
                if (match = matching_fields[field_ref])
                  match.add(expanded_term, field, metadata)
                else
                  matching_fields[field_ref] = MatchData.new(expanded_term, field, metadata)
                end
              end
              term_field_cache[term_field] = true
            end
          end
        end

        next unless clause.presence == Query::REQUIRED

        clause.fields.each do |field|
          current = required_matches[field]
          raise TypeError, "no required matches recorded for field '#{field}'" if current.nil?

          required_matches[field] = current.intersect(clause_matches)
        end
      end

      all_required = LunrSet::COMPLETE
      all_prohibited = LunrSet::EMPTY
      @fields.each do |field|
        all_required = all_required.intersect(required_matches[field]) if required_matches[field]
        all_prohibited = all_prohibited.union(prohibited_matches[field]) if prohibited_matches[field]
      end

      matching_refs = matching_fields.keys
      if q.negated?
        matching_refs = @field_vectors.keys
        matching_refs.each { |ref| matching_fields[ref] = MatchData.new }
      end

      results = []
      matches = {}
      matching_refs.each do |ref|
        field_ref = FieldRef.from_string(ref)
        doc_ref = field_ref.doc_ref
        next unless all_required.contains?(doc_ref)
        next if all_prohibited.contains?(doc_ref)

        field_vector = @field_vectors[ref]
        score = query_vectors[field_ref.field_name].similarity(field_vector)
        if (doc_match = matches[doc_ref])
          doc_match.score += score
          doc_match.match_data.combine(matching_fields[ref])
        else
          match = Result.new(doc_ref, score, matching_fields[ref])
          matches[doc_ref] = match
          results << match
        end
      end

      # A stable sort, best score first, as in lunr.js.
      results.sort_by.with_index { |r, i| [-r.score, i] }
    end

    # The index in lunr.js's serialised form (a Hash).
    def as_json
      inverted = Util.js_sort(@inverted_index.keys).map { |term| [term, @inverted_index[term]] }
      vectors = @field_vectors.map { |ref, vector| [ref, vector.as_json] }
      {
        "version" => LUNR_VERSION,
        "fields" => @fields,
        "fieldVectors" => vectors,
        "invertedIndex" => inverted,
        "pipeline" => @pipeline.to_a
      }
    end
    alias to_h as_json

    # The same JSON text as JSON.stringify(idx) in lunr.js.
    def to_json(*_args)
      JSONWriter.generate(as_json)
    end

    # Loads an index saved by lunr.js (or by this gem). Accepts a JSON string
    # or the parsed Hash.
    def self.load(serialized)
      serialized = JSON.parse(serialized) if serialized.is_a?(String)
      if serialized["version"] != LUNR_VERSION
        warn "Version mismatch when loading serialised index. Current version of lunr '#{LUNR_VERSION}' " \
             "does not match serialized index '#{serialized['version']}'"
      end

      field_vectors = {}
      serialized["fieldVectors"].each { |ref, elements| field_vectors[ref] = Vector.new(elements) }

      inverted_index = {}
      builder = TokenSet::Builder.new
      serialized["invertedIndex"].each do |term, posting|
        builder.insert(term)
        inverted_index[term] = posting
      end
      builder.finish

      new(
        inverted_index: inverted_index,
        field_vectors: field_vectors,
        token_set: builder.root,
        fields: serialized["fields"],
        pipeline: Pipeline.load(serialized["pipeline"])
      )
    end
  end
end
