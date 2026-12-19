# frozen_string_literal: true

require_relative "test_helper"
require "json"

class LunrjsTest < Minitest::Test
  Page = Struct.new(:slug, :name, :text, keyword_init: true)

  DOCS = [
    { "id" => 1, "title" => "Plant growth", "body" => "Water helps plants grow. Green plants are growing fast." },
    { "id" => 2, "title" => "Fish", "body" => "Fish swim in water and rivers." },
    { "id" => "three", "title" => "Gardening tips", "body" => "Planting seeds in spring, watering daily." }
  ].freeze

  def index(whitelist: [])
    Lunrjs.build do |b|
      b.ref "id"
      b.field "title", boost: 10
      b.field "body"
      b.metadata_whitelist = whitelist
      DOCS.each { |d| b.add(d) }
    end
  end

  def test_search_finds_stemmed_terms
    refs = index.search("planting").map(&:ref)
    assert_equal %w[1 three], refs.sort
  end

  def test_title_boost_ranks_first
    assert_equal "1", index.search("plant").first.ref
  end

  def test_required_and_prohibited
    assert_equal ["2"], index.search("+water -plant").map(&:ref)
    assert_equal %w[1 three].sort, index.search("-fish").map(&:ref).sort
  end

  def test_field_scope_wildcard_fuzzy_and_boost
    assert_equal ["2"], index.search("title:fish").map(&:ref)
    assert_equal %w[1 three].sort, index.search("gro*").map(&:ref).sort | index.search("garden*").map(&:ref).sort
    assert_equal ["2"], index.search("fsih~2").map(&:ref)
    assert_operator index.search("water^10 fish").first.score, :>, 0
  end

  def test_metadata_positions_are_kept
    result = index(whitelist: ["position"]).search("fish").first
    assert_equal({ "title" => { "position" => [[0, 4]] }, "body" => { "position" => [[0, 4]] } },
                 result.match_data.metadata["fish"])
  end

  def test_query_api_with_names
    idx = index
    results = idx.query do |q|
      q.term("water", presence: :required)
      q.term("plant", presence: :prohibited)
    end
    assert_equal ["2"], results.map(&:ref)

    results = idx.query { |q| q.term("gard", wildcard: :trailing, fields: ["title"]) }
    assert_equal ["three"], results.map(&:ref)

    results = idx.query { |q| q.term(%w[fish seeds]) }
    assert_equal %w[2 three].sort, results.map(&:ref).sort
  end

  def test_empty_query_matches_everything_like_lunr
    assert_equal 3, index.search("").length
  end

  def test_parse_errors
    error = assert_raises(Lunrjs::QueryParseError) { index.search("author:bob") }
    assert_equal "unrecognised field 'author', possible fields: 'title', 'body'", error.message
    assert_equal [0, 6], [error.start, error.finish]
    assert_raises(Lunrjs::QueryParseError) { index.search("water~") }
    assert_raises(Lunrjs::QueryParseError) { index.search("+") }
  end

  def test_save_and_load
    idx = index(whitelist: ["position"])
    json = idx.to_json
    loaded = Lunrjs::Index.load(json)
    assert_equal json, loaded.to_json
    assert_equal idx.search("water").map(&:to_h), loaded.search("water").map(&:to_h)
    assert_equal "2.3.9", JSON.parse(json)["version"]
  end

  def test_load_rejects_unknown_pipeline_function
    data = JSON.parse(index.to_json)
    data["pipeline"] = ["nope"]
    assert_raises(Lunrjs::Error) { Lunrjs::Index.load(data) }
  end

  def test_symbol_keys_objects_and_extractors
    idx = Lunrjs.build do |b|
      b.ref :slug
      b.field :name
      b.field "summary", extractor: ->(doc) { doc[:text] || doc[:name] }
      b.add({ slug: "a", name: "Ruby gems", text: "Packaging libraries" })
      b.add(Page.new(slug: "b", name: "Node packages"))
    end
    assert_equal ["a"], idx.search("librari").map(&:ref)
    assert_equal ["b"], idx.search("node").map(&:ref)
  end

  def test_document_boost
    idx = Lunrjs.build do |b|
      b.field "text"
      b.add({ "id" => "a", "text" => "apple" })
      b.add({ "id" => "b", "text" => "apple" }, boost: 5)
    end
    assert_equal "b", idx.search("apple").first.ref
  end

  def test_field_name_with_slash_is_rejected
    assert_raises(RangeError) { Lunrjs::Builder.new.field("a/b") }
  end

  def test_b_is_clamped
    builder = Lunrjs::Builder.new
    builder.b(2)
    assert_equal 1, builder.b
    builder.b(-1)
    assert_equal 0, builder.b
  end

  def test_tokenizer_counts_utf16_units
    tokens = Lunrjs::Tokenizer.call("😀 Hello-World")
    assert_equal ["😀", "hello", "world"], tokens.map(&:to_s)
    assert_equal [[0, 2], [3, 5], [9, 5]], tokens.map { |t| t.metadata["position"] }
  end

  def test_porter_stemmer_matches_lunr
    {
      "caresses" => "caress", "ponies" => "poni", "relational" => "relat", "hopeful" => "hope",
      "generalization" => "gener", "agreed" => "agre", "hopping" => "hop", "yelling" => "yell",
      "sky" => "ski", "happy" => "happi", "electricity" => "electr", "is" => "is"
    }.each { |word, stem| assert_equal stem, Lunrjs::PorterStemmer.stem(word), word }
  end

  def test_custom_pipeline_function_and_plugin
    shout = ->(token) { token.update { |s| s.tr("0", "o") } }
    Lunrjs::Pipeline.register_function(shout, "zeroToO")
    plugin = ->(builder, fn) { builder.pipeline.before(Lunrjs::STEMMER, fn) }
    idx = Lunrjs.build do |b|
      b.use(plugin, shout)
      b.field "text"
      b.add({ "id" => 1, "text" => "f00d" })
    end
    assert_equal ["1"], idx.search("food").map(&:ref)
    assert_includes Lunrjs::Builder.new.tap { |b| b.pipeline.add(shout) }.pipeline.to_a, "zeroToO"
  end

  def test_stop_words_are_not_indexed
    idx = Lunrjs.build do |b|
      b.field "text"
      b.add({ "id" => 1, "text" => "the cat and the hat" })
    end
    terms = JSON.parse(idx.to_json)["invertedIndex"].map(&:first)
    assert_equal %w[cat hat], terms
  end
end
