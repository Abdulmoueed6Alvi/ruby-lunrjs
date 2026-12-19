# frozen_string_literal: true

module Lunrjs
  # A piece of text with metadata (such as its position), as it moves through
  # the tokenizer and the pipeline.
  class Token
    attr_accessor :str, :metadata

    def initialize(str = "", metadata = nil)
      @str = str || ""
      @metadata = metadata || {}
    end

    def to_s
      @str
    end

    # Replaces the text with the block's result; returns the token.
    def update
      @str = yield(@str, @metadata)
      self
    end

    def clone_token
      Token.new(block_given? ? yield(@str, @metadata) : @str, @metadata)
    end
  end
end
