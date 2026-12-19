# frozen_string_literal: true

module Lunrjs
  # @api private
  # Helpers that make Ruby behave like the JavaScript lunr.js runs on:
  # UTF-16 strings, object key order and number formatting.
  module Util
    module_function

    # JavaScript lists integer-like object keys first, in numeric order, then
    # the rest in insertion order.
    INTEGER_KEY = /\A(?:0|[1-9][0-9]*)\z/.freeze

    def integer_key?(key)
      key.is_a?(String) && INTEGER_KEY.match?(key) && key.to_i <= 4_294_967_294
    end

    def js_keys(hash)
      ints, rest = hash.keys.partition { |k| integer_key?(k) }
      return rest if ints.empty?

      ints.sort_by(&:to_i) + rest
    end

    # Sort strings by UTF-16 code units, like Array#sort in JavaScript.
    def js_sort(strings)
      strings.sort_by { |s| utf16_key(s) }
    end

    def utf16_key(str)
      str.encode(Encoding::UTF_16BE).force_encoding(Encoding::BINARY)
    end

    def js_less?(a, b)
      (utf16_key(a) <=> utf16_key(b)).negative?
    end

    # lunr.js walks strings one UTF-16 code unit at a time. Characters outside
    # the Basic Multilingual Plane are written as two stand-in characters (one
    # per code unit) from Unicode plane 16, so that one Ruby character is one
    # JavaScript code unit. from_units turns them back.
    UNIT_BASE = 0x100000 - 0xD800

    def to_units(str)
      return str if str.ascii_only? || str.each_char.none? { |c| c.ord > 0xFFFF }

      out = +""
      str.each_char do |c|
        o = c.ord
        if o > 0xFFFF
          o -= 0x10000
          out << (UNIT_BASE + 0xD800 + (o >> 10)).chr(Encoding::UTF_8)
          out << (UNIT_BASE + 0xDC00 + (o & 0x3FF)).chr(Encoding::UTF_8)
        else
          out << c
        end
      end
      out
    end

    def from_units(str)
      return str if str.ascii_only?

      chars = str.chars
      return str if chars.none? { |c| c.ord >= 0x100000 && c.ord < 0x100800 }

      out = +""
      i = 0
      while i < chars.length
        o = chars[i].ord
        if o >= 0x100000 && o < 0x100800
          hi = o - UNIT_BASE
          lo = chars[i + 1] && (chars[i + 1].ord - UNIT_BASE)
          if hi < 0xDC00 && lo && lo >= 0xDC00 && lo <= 0xDFFF
            out << (0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00)).chr(Encoding::UTF_8)
            i += 2
            next
          end
          out << "\uFFFD" # a lone half of a pair cannot be stored in UTF-8
        else
          out << chars[i]
        end
        i += 1
      end
      out
    end

    # String#length in JavaScript.
    def js_length(str)
      str.ascii_only? ? str.bytesize : str.length + str.each_char.count { |c| c.ord > 0xFFFF }
    end

    # JavaScript's String#toLowerCase, including the final-sigma rule that
    # Ruby's downcase leaves out.
    def lowercase(text)
      return text.downcase unless text.include?("Σ")

      chars = text.chars
      chars.each_with_index.map do |c, i|
        next c.downcase unless c == "Σ"

        final_sigma?(chars, i) ? "ς" : "σ"
      end.join
    end

    CASED = /[\p{Ll}\p{Lu}\p{Lt}]/.freeze
    CASE_IGNORABLE = /[\p{Mn}\p{Me}\p{Cf}\p{Lm}\p{Sk}'.:\u00B7\u2018\u2019\u2024\uFE52\uFF07\uFF0E]/.freeze

    def final_sigma?(chars, index)
      before = index - 1
      before -= 1 while before >= 0 && chars[before].match?(CASE_IGNORABLE)
      return false unless before >= 0 && chars[before].match?(CASED)

      after = index + 1
      after += 1 while after < chars.length && chars[after].match?(CASE_IGNORABLE)
      !(after < chars.length && chars[after].match?(CASED))
    end

    # JavaScript's String(value).
    def as_string(value)
      case value
      when nil then ""
      when String then value
      when true then "true"
      when false then "false"
      when Float then js_number_string(value)
      when Array then value.map { |v| v.nil? ? "" : as_string(v) }.join(",")
      when Hash then "[object Object]"
      else value.to_s
      end
    end

    # Number::toString from the ECMAScript specification.
    def js_number_string(value)
      return value.to_s if value.is_a?(Integer)
      return "NaN" if value.nan?
      return(value.positive? ? "Infinity" : "-Infinity") if value.infinite?
      return "0" if value.zero?

      sign = value.negative? ? "-" : ""
      repr = value.abs.to_s # shortest round-trip digits
      mantissa, exp = repr.split("e")
      int_part, frac_part = mantissa.split(".")
      frac_part = "" if frac_part == "0"
      digits = int_part + frac_part.to_s
      point = int_part.length + exp.to_i
      lead = digits[/\A0*/].length
      digits = digits[lead..]
      point -= lead
      digits = digits.sub(/0+\z/, "")
      k = digits.length
      n = point
      body =
        if k <= n && n <= 21
          digits + ("0" * (n - k))
        elsif n.positive? && n <= 21
          "#{digits[0, n]}.#{digits[n..]}"
        elsif n > -6 && n <= 0
          "0.#{'0' * -n}#{digits}"
        else
          e = n - 1
          e_str = e.negative? ? "-#{-e}" : "+#{e}"
          k == 1 ? "#{digits}e#{e_str}" : "#{digits[0]}.#{digits[1..]}e#{e_str}"
        end
      sign + body
    end

    # Math.round from JavaScript (halves go up).
    def js_round(value)
      floor = value.floor
      value - floor >= 0.5 ? floor + 1 : floor
    end

    # Reads a field from a document hash (string or symbol keys) or object.
    def fetch(doc, name)
      if doc.is_a?(Hash)
        return doc[name] if doc.key?(name)

        sym = name.to_sym
        return doc[sym] if doc.key?(sym)

        nil
      elsif doc.respond_to?(name)
        doc.public_send(name)
      end
    end

    def option(hash, name)
      return nil if hash.nil?
      return hash[name] if hash.key?(name)

      hash[name.to_s]
    end
  end
end
