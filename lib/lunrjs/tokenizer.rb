# frozen_string_literal: true

module Lunrjs
  # Splits text into lower-case tokens on whitespace and hyphens, like
  # lunr.tokenizer. Each token's metadata holds its position (start and length
  # in UTF-16 code units, as lunr.js counts them) and its index.
  module Tokenizer
    # JavaScript's /[\s\-]+/: \s there includes Unicode spaces.
    DEFAULT_SEPARATOR = /[\t\n\v\f\r \u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF\-]+/.freeze

    class << self
      attr_accessor :separator

      def call(obj, metadata = nil)
        return [] if obj.nil?

        if obj.is_a?(Array)
          return obj.map { |t| Token.new(Util.lowercase(Util.as_string(t)), clone_metadata(metadata)) }
        end

        str = Util.lowercase(Util.as_string(obj))
        return split_default(str, metadata) if separator.equal?(DEFAULT_SEPARATOR)

        tokens = []
        slice_start = 0 # in code units
        piece = +""
        unit_pos = 0
        sep = separator
        str.each_char do |char|
          width = char.ord > 0xFFFF ? 2 : 1
          if char.match?(sep)
            push_token(tokens, piece, slice_start, unit_pos - slice_start, metadata) unless piece.empty?
            piece = +""
            slice_start = unit_pos + 1
          else
            piece << char
          end
          unit_pos += width
        end
        push_token(tokens, piece, slice_start, unit_pos - slice_start, metadata) unless piece.empty?
        tokens
      end

      def clone_metadata(metadata)
        return nil if metadata.nil?

        metadata.each_with_object({}) do |(k, v), out|
          raise TypeError, "clone is not deep and does not support nested objects" if v.is_a?(Hash)

          out[k] = v.is_a?(Array) ? v.dup : v
        end
      end

      private

      DEFAULT_TOKEN = /[^\t\n\v\f\r \u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF\-]+/.freeze

      # The same split with one regular expression, for the default separator.
      def split_default(str, metadata)
        tokens = []
        astral = !str.ascii_only? && str.each_char.any? { |c| c.ord > 0xFFFF }
        str.scan(DEFAULT_TOKEN) do
          m = Regexp.last_match
          piece = m[0]
          start = m.begin(0)
          length = piece.length
          if astral
            length = Util.js_length(piece)
            start = Util.js_length(str[0, start])
          end
          push_token(tokens, piece, start, length, metadata)
        end
        tokens
      end

      def push_token(tokens, piece, start, length, metadata)
        meta = clone_metadata(metadata) || {}
        meta["position"] = [start, length]
        meta["index"] = tokens.length
        tokens << Token.new(piece, meta)
      end
    end

    self.separator = DEFAULT_SEPARATOR
  end
end
