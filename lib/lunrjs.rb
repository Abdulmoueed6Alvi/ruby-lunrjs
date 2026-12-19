# frozen_string_literal: true

require_relative "lunrjs/version"

# Full-text search for Ruby that builds and reads lunr.js indexes.
module Lunrjs
  class Error < StandardError; end
end

require_relative "lunrjs/util"
require_relative "lunrjs/json_writer"
require_relative "lunrjs/token"
require_relative "lunrjs/tokenizer"
require_relative "lunrjs/pipeline"
require_relative "lunrjs/trimmer"
require_relative "lunrjs/stop_word_filter"
require_relative "lunrjs/stemmer"
require_relative "lunrjs/field_ref"
require_relative "lunrjs/vector"
require_relative "lunrjs/lunr_set"
require_relative "lunrjs/match_data"
require_relative "lunrjs/token_set"
require_relative "lunrjs/query"
require_relative "lunrjs/builder"
require_relative "lunrjs/index"

module Lunrjs
  # Builds an index with lunr.js's default pipelines (trimmer, stop words,
  # stemmer; stemmer when searching), like lunr(function () { ... }).
  #
  #   index = Lunrjs.build do |b|
  #     b.ref "id"
  #     b.field "title"
  #     b.field "body"
  #     docs.each { |doc| b.add(doc) }
  #   end
  def self.build
    builder = Builder.new
    builder.pipeline.add(TRIMMER, STOP_WORD_FILTER, STEMMER)
    builder.search_pipeline.add(STEMMER)
    yield builder
    builder.build
  end
end
