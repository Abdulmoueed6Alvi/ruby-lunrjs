# frozen_string_literal: true

module Lunrjs
  # An ordered list of functions that each token runs through, like
  # lunr.Pipeline. A function takes (token, index, tokens) and returns a
  # token, an array of tokens, or nil (or "") to drop the token.
  #
  # Functions must be registered with a label to be saved in an index.
  class Pipeline
    @registered_functions = {}

    class << self
      attr_reader :registered_functions

      def register_function(fn, label)
        warn "Overwriting existing registered function: #{label}" if @registered_functions.key?(label)
        fn.define_singleton_method(:label) { label } unless fn.respond_to?(:label) && fn.label == label
        @registered_functions[label] = fn
      end

      def load(serialised)
        pipeline = new
        serialised.each do |name|
          fn = @registered_functions[name]
          raise Error, "Cannot load unregistered function: #{name}" unless fn

          pipeline.add(fn)
        end
        pipeline
      end

      def warn_if_function_not_registered(fn)
        registered = fn.respond_to?(:label) && @registered_functions.key?(fn.label)
        warn "Function is not registered with pipeline. This may cause problems when serialising the index." unless registered
      end
    end

    attr_reader :stack

    def initialize
      @stack = []
    end

    def add(*fns)
      fns.each do |fn|
        self.class.warn_if_function_not_registered(fn)
        @stack << fn
      end
      self
    end

    def after(existing_fn, new_fn)
      self.class.warn_if_function_not_registered(new_fn)
      pos = @stack.index(existing_fn) or raise Error, "Cannot find existingFn"
      @stack.insert(pos + 1, new_fn)
    end

    def before(existing_fn, new_fn)
      self.class.warn_if_function_not_registered(new_fn)
      pos = @stack.index(existing_fn) or raise Error, "Cannot find existingFn"
      @stack.insert(pos, new_fn)
    end

    def remove(fn)
      pos = @stack.index(fn)
      @stack.delete_at(pos) if pos
    end

    def run(tokens)
      @stack.each do |fn|
        memo = []
        tokens.each_with_index do |token, j|
          result = call_fn(fn, token, j, tokens)
          next if result.nil? || result == ""

          result.is_a?(Array) ? memo.concat(result) : memo << result
        end
        tokens = memo
      end
      tokens
    end

    def run_string(str, metadata = nil)
      run([Token.new(str, metadata)]).map(&:to_s)
    end

    def reset
      @stack = []
    end

    def to_a
      @stack.map do |fn|
        self.class.warn_if_function_not_registered(fn)
        fn.respond_to?(:label) ? fn.label : nil
      end
    end
    alias as_json to_a

    private

    def call_fn(fn, token, index, tokens)
      arity = fn.respond_to?(:arity) ? fn.arity : fn.method(:call).arity
      case arity
      when 1 then fn.call(token)
      when 2 then fn.call(token, index)
      else fn.call(token, index, tokens)
      end
    end
  end
end
