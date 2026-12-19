# frozen_string_literal: true

require "json"

module Lunrjs
  # Writes JSON the way JavaScript's JSON.stringify does: object keys in
  # JavaScript order and numbers in JavaScript form (1 rather than 1.0).
  module JSONWriter
    module_function

    def generate(value)
      out = +""
      write(value, out)
      out
    end

    def write(value, out)
      case value
      when Hash
        out << "{"
        first = true
        Util.js_keys(value).each do |k|
          out << "," unless first
          first = false
          out << JSON.generate(k.to_s) << ":"
          write(value[k], out)
        end
        out << "}"
      when Array
        out << "["
        value.each_with_index do |v, i|
          out << "," if i.positive?
          write(v, out)
        end
        out << "]"
      when String then out << JSON.generate(value)
      when Symbol then out << JSON.generate(value.to_s)
      when Integer then out << value.to_s
      when Float then out << (value.finite? ? Util.js_number_string(value) : "null")
      when true then out << "true"
      when false then out << "false"
      when nil then out << "null"
      else
        value.respond_to?(:as_json) ? write(value.as_json, out) : out << JSON.generate(value.to_s)
      end
    end
  end
end
