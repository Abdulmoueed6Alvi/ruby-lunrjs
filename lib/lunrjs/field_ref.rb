# frozen_string_literal: true

module Lunrjs
  # Names one field of one document: "fieldName/docRef".
  class FieldRef
    JOINER = "/"

    attr_reader :doc_ref, :field_name

    def self.from_string(str)
      n = str.index(JOINER) or raise Error, "malformed field ref string"
      new(str[(n + 1)..], str[0, n], str)
    end

    def initialize(doc_ref, field_name, string_value = nil)
      @doc_ref = doc_ref
      @field_name = field_name
      @string_value = string_value
    end

    def to_s
      @string_value ||= "#{@field_name}#{JOINER}#{@doc_ref}"
    end
  end
end
