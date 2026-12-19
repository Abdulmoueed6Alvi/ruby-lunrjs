# frozen_string_literal: true

module Lunrjs
  # Collects documents and builds an Index, like lunr.Builder.
  #
  #   index = Lunrjs::Builder.new.tap do |b|
  #     b.ref "id"
  #     b.field "title", boost: 10
  #     b.field "body"
  #     docs.each { |doc| b.add(doc) }
  #   end.build
  #
  # Lunrjs.build { |b| ... } does the same with the default pipelines.
  class Builder
    attr_accessor :tokenizer, :metadata_whitelist
    attr_reader :pipeline, :search_pipeline, :document_count, :inverted_index,
                :field_term_frequencies, :field_lengths, :average_field_length,
                :field_vectors, :token_set

    def initialize
      @ref = "id"
      @fields = {}
      @documents = {}
      @inverted_index = {}
      @field_term_frequencies = {}
      @field_lengths = {}
      @tokenizer = Tokenizer
      @pipeline = Pipeline.new
      @search_pipeline = Pipeline.new
      @document_count = 0
      @b = 0.75
      @k1 = 1.2
      @term_index = 0
      @metadata_whitelist = []
    end

    # The document field used as each document's ref (default "id").
    def ref(ref = nil)
      return @ref if ref.nil?

      @ref = ref.to_s
    end

    # Adds a field to index. Options: boost: (number), extractor: (a callable
    # that takes the document and returns the field's value).
    def field(field_name, attributes = {})
      field_name = field_name.to_s
      raise RangeError, "Field '#{field_name}' contains illegal character '/'" if field_name.include?("/")

      @fields[field_name] = attributes || {}
    end

    def fields
      Util.js_keys(@fields)
    end

    # How much field length affects scores, from 0 to 1 (default 0.75).
    def b(number = nil)
      return @b if number.nil?

      @b = number.negative? ? 0 : [number, 1].min
    end

    # How fast repeated terms stop adding to the score (default 1.2).
    def k1(number = nil)
      return @k1 if number.nil?

      @k1 = number
    end

    # Adds a document. Attributes: boost: (number) raises all its scores.
    def add(doc, attributes = nil)
      doc_ref = Util.as_string(Util.fetch(doc, @ref))
      field_names = fields
      @documents[doc_ref] = attributes || {}
      @document_count += 1

      field_names.each do |field_name|
        extractor = Util.option(@fields[field_name], :extractor)
        value = extractor ? extractor.call(doc) : Util.fetch(doc, field_name)
        tokens = @tokenizer.call(value, { "fields" => [field_name] })
        terms = @pipeline.run(tokens)
        field_ref = FieldRef.new(doc_ref, field_name).to_s
        field_terms = {}

        @field_term_frequencies[field_ref] = field_terms
        @field_lengths[field_ref] = terms.length

        terms.each do |token|
          term = token.to_s
          field_terms[term] = (field_terms[term] || 0) + 1

          unless @inverted_index.key?(term)
            posting = { "_index" => @term_index }
            @term_index += 1
            field_names.each { |f| posting[f] = {} }
            @inverted_index[term] = posting
          end

          doc_entry = (@inverted_index[term][field_name][doc_ref] ||= {})
          @metadata_whitelist.each do |key|
            (doc_entry[key] ||= []) << token.metadata[key]
          end
        end
      end
      self
    end

    def build
      calculate_average_field_lengths
      create_field_vectors
      create_token_set
      Index.new(
        inverted_index: @inverted_index,
        field_vectors: @field_vectors,
        token_set: @token_set,
        fields: fields,
        pipeline: @search_pipeline
      )
    end

    # Applies a plugin: calls it with the builder and any extra arguments.
    def use(plugin, *args)
      plugin.call(self, *args)
      self
    end

    private

    def calculate_average_field_lengths
      accumulator = {}
      documents_with_field = {}
      @field_lengths.each do |ref, length|
        field = FieldRef.from_string(ref).field_name
        documents_with_field[field] = (documents_with_field[field] || 0) + 1
        accumulator[field] = (accumulator[field] || 0) + length
      end
      fields.each do |name|
        accumulator[name] = documents_with_field[name] ? accumulator[name].fdiv(documents_with_field[name]) : Float::NAN
      end
      @average_field_length = accumulator
    end

    def create_field_vectors
      field_vectors = {}
      idf_cache = {}
      @field_term_frequencies.each do |ref, term_frequencies|
        field_ref = FieldRef.from_string(ref)
        field_name = field_ref.field_name
        field_length = @field_lengths[ref]
        vector = Vector.new
        field_boost = Util.option(@fields[field_name], :boost) || 1
        doc_boost = Util.option(@documents[field_ref.doc_ref], :boost) || 1
        field_boost = 1 if field_boost == 0 # JavaScript's "|| 1"
        doc_boost = 1 if doc_boost == 0

        Util.js_keys(term_frequencies).each do |term|
          tf = term_frequencies[term]
          posting = @inverted_index[term]
          idf = (idf_cache[term] ||= Lunrjs.idf(posting, @document_count))
          score = idf * ((@k1 + 1) * tf) /
                  ((@k1 * (1 - @b + (@b * (field_length / @average_field_length[field_name])))) + tf)
          score *= field_boost
          score *= doc_boost
          vector.insert(posting["_index"], Util.js_round(score * 1000) / 1000.0)
        end
        field_vectors[ref] = vector
      end
      @field_vectors = field_vectors
    end

    def create_token_set
      @token_set = TokenSet.from_array(Util.js_sort(@inverted_index.keys))
    end
  end

  # The inverse document frequency lunr.js uses for a term's posting.
  def self.idf(posting, document_count)
    with_term = 0
    posting.each do |field, docs|
      next if field == "_index"

      with_term += docs.length
    end
    x = (document_count - with_term + 0.5) / (with_term + 0.5)
    Math.log(1 + x.abs)
  end
end
