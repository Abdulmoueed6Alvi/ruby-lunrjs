# frozen_string_literal: true

module Lunrjs
  # A query made of clauses, like lunr.Query. Build one in Index#query:
  #
  #   index.query do |q|
  #     q.term("plant", fields: ["title"], boost: 10)
  #     q.term("water", presence: Lunrjs::Query::REQUIRED)
  #     q.term("flow", wildcard: Lunrjs::Query::WILDCARD_TRAILING)
  #   end
  class Query
    WILDCARD = "*"
    WILDCARD_NONE = 0
    WILDCARD_LEADING = 1
    WILDCARD_TRAILING = 2

    OPTIONAL = 1
    REQUIRED = 2
    PROHIBITED = 3

    PRESENCE_NAMES = { optional: OPTIONAL, required: REQUIRED, prohibited: PROHIBITED }.freeze
    WILDCARD_NAMES = { none: WILDCARD_NONE, leading: WILDCARD_LEADING, trailing: WILDCARD_TRAILING,
                       both: WILDCARD_LEADING | WILDCARD_TRAILING }.freeze

    # One clause of a query.
    class Clause
      attr_accessor :term, :fields, :boost, :use_pipeline, :wildcard, :presence, :edit_distance

      def to_h
        h = { "term" => term, "fields" => fields, "boost" => boost, "usePipeline" => use_pipeline,
              "wildcard" => wildcard, "presence" => presence }
        h["editDistance"] = edit_distance unless edit_distance.nil?
        h
      end
    end

    attr_reader :clauses, :all_fields

    def initialize(all_fields)
      @clauses = []
      @all_fields = all_fields
    end

    # Adds a clause. Accepts a Clause or a hash with :term and the options of #term.
    def clause(clause)
      clause = build_clause(clause) if clause.is_a?(Hash)
      clause.fields = @all_fields if clause.fields.nil?
      clause.boost = 1 if clause.boost.nil?
      clause.use_pipeline = true if clause.use_pipeline.nil?
      clause.wildcard = WILDCARD_NONE if clause.wildcard.nil?
      if (clause.wildcard & WILDCARD_LEADING) != 0 && clause.term[0] != WILDCARD
        clause.term = "*#{clause.term}"
      end
      if (clause.wildcard & WILDCARD_TRAILING) != 0 && clause.term[-1] != WILDCARD
        clause.term = "#{clause.term}*"
      end
      clause.presence = OPTIONAL if clause.presence.nil?
      @clauses << clause
      self
    end

    # True when every clause is prohibited (or there are none).
    def negated?
      @clauses.all? { |c| c.presence == PROHIBITED }
    end

    # Adds a term (or an array of terms, each with the same options).
    # Options: fields:, boost:, use_pipeline:, wildcard:, presence:, edit_distance:.
    def term(term, options = {})
      if term.is_a?(Array)
        term.each { |t| self.term(t, options.dup) }
        return self
      end
      clause(options.merge(term: Util.as_string(term)))
    end

    private

    def build_clause(hash)
      c = Clause.new
      hash.each do |k, v|
        case k.to_s
        when "term" then c.term = Util.as_string(v)
        when "fields" then c.fields = Array(v).map(&:to_s)
        when "boost" then c.boost = v
        when "use_pipeline", "usePipeline" then c.use_pipeline = v
        when "wildcard" then c.wildcard = WILDCARD_NAMES.fetch(v, v)
        when "presence" then c.presence = PRESENCE_NAMES.fetch(v, v)
        when "edit_distance", "editDistance" then c.edit_distance = v
        else raise ArgumentError, "unknown clause option: #{k}"
        end
      end
      c
    end
  end

  # Raised when Index#search cannot parse its query string. start and finish
  # are positions in UTF-16 code units, as in lunr.js.
  class QueryParseError < Error
    attr_reader :start, :finish

    def initialize(message, start, finish)
      super(message)
      @start = start
      @finish = finish
    end
  end

  # Splits a query string into lexemes, like lunr.QueryLexer.
  class QueryLexer
    EOS = "EOS"
    FIELD = "FIELD"
    TERM = "TERM"
    EDIT_DISTANCE = "EDIT_DISTANCE"
    BOOST = "BOOST"
    PRESENCE = "PRESENCE"

    Lexeme = Struct.new(:type, :str, :start, :end)

    attr_reader :lexemes

    def initialize(str)
      @lexemes = []
      @str = Util.to_units(str)
      @length = @str.length
      @pos = 0
      @start = 0
      @escape_char_positions = []
    end

    def run
      state = :lex_text
      state = send(state) while state
      self
    end

    private

    def slice_string
      sub_slices = []
      slice_start = @start
      @escape_char_positions.each do |slice_end|
        sub_slices << (@str[slice_start...slice_end] || "")
        slice_start = slice_end + 1
      end
      sub_slices << (@str[slice_start...@pos] || "")
      @escape_char_positions.clear
      Util.from_units(sub_slices.join)
    end

    def emit(type)
      @lexemes << Lexeme.new(type, slice_string, @start, @pos)
      @start = @pos
    end

    def escape_character
      @escape_char_positions << (@pos - 1)
      @pos += 1
    end

    def next_char
      return EOS if @pos >= @length

      char = @str[@pos]
      @pos += 1
      char
    end

    def width
      @pos - @start
    end

    def ignore
      @pos += 1 if @start == @pos
      @start = @pos
    end

    def backup
      @pos -= 1
    end

    def accept_digit_run
      char = nil
      loop do
        char = next_char
        code = char.ord
        break unless code > 47 && code < 58
      end
      backup if char != EOS
    end

    def more?
      @pos < @length
    end

    def lex_field
      backup
      emit(FIELD)
      ignore
      :lex_text
    end

    def lex_term
      if width > 1
        backup
        emit(TERM)
      end
      ignore
      :lex_text if more?
    end

    def lex_edit_distance
      ignore
      accept_digit_run
      emit(EDIT_DISTANCE)
      :lex_text
    end

    def lex_boost
      ignore
      accept_digit_run
      emit(BOOST)
      :lex_text
    end

    def lex_eos
      emit(TERM) if width.positive?
      nil
    end

    def lex_text
      loop do
        char = next_char
        return :lex_eos if char == EOS

        if char.ord == 92
          escape_character
          next
        end
        return :lex_field if char == ":"

        if char == "~"
          backup
          emit(TERM) if width.positive?
          return :lex_edit_distance
        end
        if char == "^"
          backup
          emit(TERM) if width.positive?
          return :lex_boost
        end
        if (char == "+" || char == "-") && width == 1
          emit(PRESENCE)
          return :lex_text
        end
        return :lex_term if char.match?(Tokenizer.separator)
      end
    end
  end

  # Turns a query string into clauses, like lunr.QueryParser. The syntax:
  # "foo bar" (either), "+foo" (required), "-foo" (prohibited),
  # "title:foo" (one field), "foo*" (wildcard), "foo~1" (fuzzy),
  # "foo^10" (boost), and "\:" to escape a special character.
  class QueryParser
    def initialize(str, query)
      @lexer = QueryLexer.new(str)
      @query = query
      @current_clause = {}
      @lexeme_idx = 0
    end

    def parse
      @lexer.run
      @lexemes = @lexer.lexemes
      state = :parse_clause
      state = send(state) while state
      @query
    end

    private

    def peek_lexeme
      @lexemes[@lexeme_idx]
    end

    def consume_lexeme
      lexeme = peek_lexeme
      @lexeme_idx += 1
      lexeme
    end

    def next_clause
      @query.clause(@current_clause)
      @current_clause = {}
    end

    def error(message, lexeme)
      raise QueryParseError.new(message, lexeme.start, lexeme.end)
    end

    def parse_clause
      lexeme = peek_lexeme
      return nil if lexeme.nil?

      case lexeme.type
      when QueryLexer::PRESENCE then :parse_presence
      when QueryLexer::FIELD then :parse_field
      when QueryLexer::TERM then :parse_term
      else
        message = "expected either a field or a term, found #{lexeme.type}"
        message += " with value '#{lexeme.str}'" unless lexeme.str.empty?
        error(message, lexeme)
      end
    end

    def parse_presence
      lexeme = consume_lexeme
      return nil if lexeme.nil?

      case lexeme.str
      when "-" then @current_clause[:presence] = Query::PROHIBITED
      when "+" then @current_clause[:presence] = Query::REQUIRED
      else error("unrecognised presence operator'#{lexeme.str}'", lexeme)
      end

      nxt = peek_lexeme
      error("expecting term or field, found nothing", lexeme) if nxt.nil?
      case nxt.type
      when QueryLexer::FIELD then :parse_field
      when QueryLexer::TERM then :parse_term
      else error("expecting term or field, found '#{nxt.type}'", nxt)
      end
    end

    def parse_field
      lexeme = consume_lexeme
      return nil if lexeme.nil?

      unless @query.all_fields.include?(lexeme.str)
        possible = @query.all_fields.map { |f| "'#{f}'" }.join(", ")
        error("unrecognised field '#{lexeme.str}', possible fields: #{possible}", lexeme)
      end
      @current_clause[:fields] = [lexeme.str]

      nxt = peek_lexeme
      error("expecting term, found nothing", lexeme) if nxt.nil?
      return :parse_term if nxt.type == QueryLexer::TERM

      error("expecting term, found '#{nxt.type}'", nxt)
    end

    def parse_term
      lexeme = consume_lexeme
      return nil if lexeme.nil?

      @current_clause[:term] = Util.lowercase(lexeme.str)
      @current_clause[:use_pipeline] = false if lexeme.str.include?("*")
      after_clause_part
    end

    def parse_edit_distance
      lexeme = consume_lexeme
      return nil if lexeme.nil?

      value = js_parse_int(lexeme.str)
      error("edit distance must be numeric", lexeme) if value.nil?
      @current_clause[:edit_distance] = value
      after_clause_part
    end

    def parse_boost
      lexeme = consume_lexeme
      return nil if lexeme.nil?

      value = js_parse_int(lexeme.str)
      error("boost must be numeric", lexeme) if value.nil?
      @current_clause[:boost] = value
      after_clause_part
    end

    def after_clause_part
      nxt = peek_lexeme
      if nxt.nil?
        next_clause
        return nil
      end
      case nxt.type
      when QueryLexer::TERM
        next_clause
        :parse_term
      when QueryLexer::FIELD
        next_clause
        :parse_field
      when QueryLexer::EDIT_DISTANCE then :parse_edit_distance
      when QueryLexer::BOOST then :parse_boost
      when QueryLexer::PRESENCE
        next_clause
        :parse_presence
      else error("Unexpected lexeme type '#{nxt.type}'", nxt)
      end
    end

    # parseInt(str, 10); the lexer only hands over runs of ASCII digits.
    def js_parse_int(str)
      m = str.match(/\A[\t\n\v\f\r \u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]*([+-]?\d+)/)
      m && m[1].to_i
    end
  end
end
