# frozen_string_literal: true

module Lunrjs
  # A finite state automaton over terms, like lunr.TokenSet. It holds the
  # index's terms and expands wildcard and fuzzy query terms against them.
  #
  # Edge labels are single JavaScript code units (see Util.to_units), so a
  # character outside the Basic Multilingual Plane takes two edges, as in
  # lunr.js.
  class TokenSet
    attr_accessor :final, :edges, :str_cache
    attr_reader :id

    @next_id = 1

    class << self
      def next_id!
        id = @next_id
        @next_id += 1
        id
      end

      def from_array(words)
        builder = Builder.new
        words.each { |w| builder.insert(w) }
        builder.finish
        builder.root
      end

      def from_clause(clause)
        if clause.edit_distance
          from_fuzzy_string(clause.term, clause.edit_distance)
        else
          from_string(clause.term)
        end
      end

      def from_fuzzy_string(word, edit_distance)
        root = new
        stack = [[root, edit_distance, Util.to_units(word)]]
        until stack.empty?
          node, edits, str = stack.pop

          if str.length.positive?
            char = str[0]
            no_edit = (node.edges[char] ||= new)
            no_edit.final = true if str.length == 1
            stack.push([no_edit, edits, str[1..]])
          end

          next if edits.zero?

          insertion = (node.edges["*"] ||= new)
          insertion.final = true if str.empty?
          stack.push([insertion, edits - 1, str])

          stack.push([node, edits - 1, str[1..]]) if str.length > 1

          node.final = true if str.length == 1

          if str.length >= 1
            substitution = (node.edges["*"] ||= new)
            substitution.final = true if str.length == 1
            stack.push([substitution, edits - 1, str[1..]])
          end

          next unless str.length > 1

          char_a = str[0]
          char_b = str[1]
          transpose = (node.edges[char_b] ||= new)
          transpose.final = true if str.length == 1
          stack.push([transpose, edits - 1, char_a + str[2..]])
        end
        root
      end

      def from_string(word)
        node = new
        root = node
        str = Util.to_units(word)
        len = str.length
        str.each_char.with_index do |char, i|
          final = (i == len - 1)
          if char == "*"
            node.edges[char] = node
            node.final = final
          else
            nxt = new
            nxt.final = final
            node.edges[char] = nxt
            node = nxt
          end
        end
        root
      end
    end

    def initialize
      @final = false
      @edges = {}
      @id = TokenSet.next_id!
    end

    # The words in this set, in the order lunr.js lists them.
    def to_array
      words = []
      stack = [["", self]]
      until stack.empty?
        prefix, node = stack.pop
        words << Util.from_units(prefix) if node.final
        Util.js_keys(node.edges).each { |edge| stack.push([prefix + edge, node.edges[edge]]) }
      end
      words
    end

    def to_s
      return @str_cache if @str_cache

      str = +(@final ? "1" : "0")
      @edges.keys.sort.each { |label| str << label << @edges[label].id.to_s }
      str
    end

    def intersect(other)
      output = TokenSet.new
      stack = [[other, output, self]]
      until stack.empty?
        q_node, out, node = stack.pop
        n_edges = Util.js_keys(node.edges)
        Util.js_keys(q_node.edges).each do |q_edge|
          n_edges.each do |n_edge|
            next unless n_edge == q_edge || q_edge == "*"

            n = node.edges[n_edge]
            q = q_node.edges[q_edge]
            final = n.final && q.final
            if (nxt = out.edges[n_edge])
              nxt.final ||= final
            else
              nxt = TokenSet.new
              nxt.final = final
              out.edges[n_edge] = nxt
            end
            stack.push([q, nxt, n])
          end
        end
      end
      output
    end

    # Builds a minimal TokenSet from words given in sorted order.
    class Builder
      attr_reader :root

      def initialize
        @previous_word = ""
        @previous_original = ""
        @root = TokenSet.new
        @unchecked_nodes = []
        @minimized_nodes = {}
      end

      def insert(word)
        raise Error, "Out of order word insertion" if Util.js_less?(word, @previous_original)

        @previous_original = word
        word = Util.to_units(word)
        common_prefix = 0
        limit = [word.length, @previous_word.length].min
        common_prefix += 1 while common_prefix < limit && word[common_prefix] == @previous_word[common_prefix]

        minimize(common_prefix)
        node = @unchecked_nodes.empty? ? @root : @unchecked_nodes.last[2]

        (common_prefix...word.length).each do |i|
          nxt = TokenSet.new
          char = word[i]
          node.edges[char] = nxt
          @unchecked_nodes.push([node, char, nxt])
          node = nxt
        end
        node.final = true
        @previous_word = word
      end

      def finish
        minimize(0)
      end

      private

      def minimize(down_to)
        (@unchecked_nodes.length - 1).downto(down_to) do |i|
          parent, char, child = @unchecked_nodes[i]
          key = child.to_s
          if @minimized_nodes.key?(key)
            parent.edges[char] = @minimized_nodes[key]
          else
            child.str_cache = key
            @minimized_nodes[key] = child
          end
          @unchecked_nodes.pop
        end
      end
    end
  end
end
