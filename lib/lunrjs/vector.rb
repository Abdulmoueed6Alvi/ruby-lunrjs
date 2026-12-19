# frozen_string_literal: true

module Lunrjs
  # A sparse vector stored as a flat array [index, value, index, value, ...]
  # sorted by index, like lunr.Vector.
  class Vector
    attr_reader :elements

    def initialize(elements = nil)
      @magnitude = 0
      @elements = elements || []
    end

    def position_for_index(index)
      return 0 if @elements.empty?

      start = 0
      finish = @elements.length / 2
      slice_length = finish - start
      pivot_point = slice_length / 2
      pivot_index = @elements[pivot_point * 2]

      while slice_length > 1
        start = pivot_point if pivot_index < index
        finish = pivot_point if pivot_index > index
        break if pivot_index == index

        slice_length = finish - start
        pivot_point = start + (slice_length / 2)
        pivot_index = @elements[pivot_point * 2]
      end

      return pivot_point * 2 if pivot_index == index || pivot_index > index

      (pivot_point + 1) * 2
    end

    def insert(insert_idx, val)
      upsert(insert_idx, val) { raise Error, "duplicate index" }
    end

    def upsert(insert_idx, val)
      @magnitude = 0
      position = position_for_index(insert_idx)
      if @elements[position] == insert_idx
        @elements[position + 1] = yield(@elements[position + 1], val)
      else
        @elements.insert(position, insert_idx, val)
      end
    end

    def magnitude
      return @magnitude if @magnitude != 0

      sum = 0
      i = 1
      while i < @elements.length
        v = @elements[i]
        sum += v * v
        i += 2
      end
      @magnitude = Math.sqrt(sum)
    end

    def dot(other)
      product = 0
      a = @elements
      b = other.elements
      i = 0
      j = 0
      while i < a.length && j < b.length
        av = a[i]
        bv = b[j]
        if av < bv
          i += 2
        elsif av > bv
          j += 2
        else
          product += a[i + 1] * b[j + 1]
          i += 2
          j += 2
        end
      end
      product
    end

    def similarity(other)
      mag = magnitude
      return 0 if mag.zero?

      result = dot(other) / mag.to_f
      result.nan? ? 0 : result
    end

    def to_a
      (1...@elements.length).step(2).map { |i| @elements[i] }
    end

    def as_json
      @elements
    end
  end
end
