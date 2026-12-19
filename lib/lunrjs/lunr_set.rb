# frozen_string_literal: true

module Lunrjs
  # A set of document refs used while running a query, with the special
  # sets COMPLETE (everything) and EMPTY, like lunr.Set.
  class LunrSet
    attr_reader :elements

    def initialize(elements = nil)
      @elements = {}
      (elements || []).each { |e| @elements[e] = true }
    end

    def length
      @elements.length
    end

    def contains?(object)
      @elements.key?(object)
    end

    def intersect(other)
      return self if other.equal?(COMPLETE)
      return other if other.equal?(EMPTY)

      a, b = length < other.length ? [self, other] : [other, self]
      LunrSet.new(a.elements.keys.select { |e| b.elements.key?(e) })
    end

    def union(other)
      return COMPLETE if other.equal?(COMPLETE)
      return self if other.equal?(EMPTY)

      LunrSet.new(@elements.keys + other.elements.keys)
    end

    COMPLETE = Object.new
    class << COMPLETE
      def intersect(other)
        other
      end

      def union(_other)
        self
      end

      def contains?(_object)
        true
      end
    end

    EMPTY = Object.new
    class << EMPTY
      def intersect(_other)
        self
      end

      def union(other)
        other
      end

      def contains?(_object)
        false
      end
    end
  end
end
