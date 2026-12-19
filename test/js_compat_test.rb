# frozen_string_literal: true

require_relative "test_helper"
require "json"
require "open3"

# Builds random indexes and runs random queries in both this gem and lunr.js
# 2.3.9 (in Node), and checks that the index JSON is the same text and the
# results are the same. Skipped when Node or test/js/node_modules is missing,
# unless LUNRJS_REQUIRE_JS=1.
class JsCompatTest < Minitest::Test
  JS_DIR = File.expand_path("js", __dir__)

  WORDS = %w[
    running runs runner run ran connection connections connected connecting
    relational conditional generalization happiness hopeful caresses ponies
    ties caress cats feed agreed plastered motoring sing conflated troubled
    sized hopping tanned falling hissing fizzed failing filing happy sky yes
    yellow yelling year yearly y yy plant plants planted planting water waters
    watering fish fishes fishing swim swimming grow grows growth green
    electricity electrical electric generate generator general 2023 42 007 1
    12 2 c++ node.js e-mail state-of-the-art ... !!! --- naïve café straße
    Σίσυφος ΣΑΣ résumé İstanbul the and a is constructor __proto__ toString
    a*b star* über éclair 😀 🎉hello zoo zoom zoology adoption adopted
    rational national nationalize hopefulness goodness argument arguing
    _under_ x_y ok Ok OK 😀ed 😀😀ing 🎉🎉s 𝒳yz y😀ying 😀😀 a😀b ΟΔΟΣ λόγος
  ].freeze

  FIELD_SETS = [%w[title body], %w[body], %w[title body tags], %w[1 name], %w[text 20 title]].freeze

  def self.node_ready?
    system("node", "--version", out: File::NULL, err: File::NULL) &&
      File.directory?(File.join(JS_DIR, "node_modules", "lunr"))
  end

  def setup
    return if self.class.node_ready?
    raise "Node.js and test/js/node_modules are required" if ENV["LUNRJS_REQUIRE_JS"] == "1"

    skip "Node.js or test/js/node_modules not available (run npm install in test/js)"
  end

  def run_js(scenarios)
    out, err, status = Open3.capture3("node", "compat.mjs", stdin_data: JSON.generate(scenarios), chdir: JS_DIR)
    raise "node failed: #{err}" unless status.success?

    JSON.parse(out)
  end

  def sentence(rng, min = 0, max = 12)
    seps = [" ", " ", " ", "-", "  ", "\t", " - ", "\u00A0", "\n"]
    words = Array.new(rng.rand(min..max)) do
      w = WORDS.sample(random: rng)
      w = w.capitalize if rng.rand < 0.2
      w = w.upcase if rng.rand < 0.05
      w
    end
    words.map.with_index { |w, i| i.zero? ? w : seps.sample(random: rng) + w }.join
  end

  def field_value(rng)
    case rng.rand(12)
    when 0 then nil
    when 1 then Array.new(rng.rand(0..3)) { WORDS.sample(random: rng) }
    when 2 then rng.rand(0..3000)
    when 3 then ""
    else sentence(rng)
    end
  end

  def random_scenario(rng)
    names = FIELD_SETS.sample(random: rng)
    fields = names.map do |n|
      f = { "name" => n }
      f["boost"] = [1, 2, 5, 10, 2.5, 0].sample(random: rng) if rng.rand < 0.5
      f
    end
    fields << { "name" => "summary", "from" => "abstract" } if rng.rand < 0.3
    refs = [rng.rand(0..30), "doc-#{rng.rand(0..30)}", rng.rand(0..30).to_s, "x/#{rng.rand(9)}"]
    docs = Array.new(rng.rand(1..14)) do
      doc = { "id" => refs.sample(random: rng) }
      doc["id"] = rng.rand(0..30) if rng.rand < 0.5
      names.each { |n| doc[n] = field_value(rng) }
      doc["abstract"] = sentence(rng, 0, 6)
      d = { "doc" => doc }
      d["boost"] = [0.5, 2, 3].sample(random: rng) if rng.rand < 0.2
      d
    end
    scenario = {
      "fields" => fields,
      "docs" => docs,
      "whitelist" => [[], ["position"], %w[position index], ["fields"]].sample(random: rng)
    }
    scenario["b"] = [0, 0.5, 1, 1.5, -1].sample(random: rng) if rng.rand < 0.2
    scenario["k1"] = [0.5, 2, 1.2].sample(random: rng) if rng.rand < 0.2
    all_names = fields.map { |f| f["name"] }
    scenario["queries"] = Array.new(12) { random_query(rng, all_names) } +
                          Array.new(3) { random_clauses(rng, all_names) }
    scenario
  end

  def random_term(rng)
    w = WORDS.sample(random: rng)
    w = w[0, rng.rand(1..[w.length, 1].max)] if rng.rand < 0.3
    case rng.rand(10)
    when 0 then "#{w}*"
    when 1 then "*#{w}"
    when 2 then "#{w[0, 2]}*#{w[3..]}"
    when 3 then "#{w}~#{rng.rand(0..2)}"
    when 4 then "#{w}^#{rng.rand(0..12)}"
    else w
    end
  end

  def random_query(rng, fields)
    oddities = ["", " ", "unknown:foo", "foo~", "foo^", "title:", "+", "-", ":foo", "foo:bar",
                "\\:colon", "a\\ b", "+-x", "--x", "x^2~1", "x~1^3", "~", "^", "*", "**", "\\", "+\\"]
    return oddities.sample(random: rng) if rng.rand < 0.15

    Array.new(rng.rand(1..4)) do
      part = random_term(rng)
      part = "#{fields.sample(random: rng)}:#{part}" if rng.rand < 0.25
      part = ["+", "-"].sample(random: rng) + part if rng.rand < 0.3
      part
    end.join(" ")
  end

  def random_clauses(rng, fields)
    Array.new(rng.rand(1..3)) do
      options = {}
      options["fields"] = fields.sample(rng.rand(1..fields.length), random: rng) if rng.rand < 0.4
      options["boost"] = rng.rand(1..10) if rng.rand < 0.3
      options["wildcard"] = rng.rand(0..3) if rng.rand < 0.3
      options["presence"] = rng.rand(1..3) if rng.rand < 0.4
      options["editDistance"] = rng.rand(0..2) if rng.rand < 0.2
      options["usePipeline"] = false if rng.rand < 0.2
      { "term" => WORDS.sample(random: rng).downcase, "options" => options }
    end
  end

  def build_ruby(scenario)
    Lunrjs.build do |b|
      b.ref "id"
      scenario["fields"].each do |f|
        attrs = {}
        attrs[:boost] = f["boost"] if f.key?("boost")
        attrs[:extractor] = ->(doc) { doc[f["from"]] } if f["from"]
        b.field f["name"], attrs
      end
      b.b(scenario["b"]) if scenario.key?("b")
      b.k1(scenario["k1"]) if scenario.key?("k1")
      b.metadata_whitelist = scenario["whitelist"]
      scenario["docs"].each { |d| b.add(d["doc"], d.key?("boost") ? { boost: d["boost"] } : nil) }
    end
  end

  def ruby_queries(index, queries)
    queries.map do |q|
      results =
        if q.is_a?(String)
          index.search(q)
        else
          index.query { |query| q.each { |c| query.term(c["term"], c["options"].dup) } }
        end
      { "results" => results.map(&:to_h) }
    rescue Lunrjs::QueryParseError => e
      { "error" => { "message" => e.message, "start" => e.start, "end" => e.finish } }
    end
  end

  def normalize(value)
    JSON.parse(Lunrjs::JSONWriter.generate(value))
  end

  def assert_same_queries(expected, actual, context)
    expected.each_with_index do |exp, i|
      act = normalize(actual[i])
      if exp["error"]
        assert_equal exp["error"], act["error"], "#{context} query #{i}"
        next
      end
      refute act.key?("error"), "#{context} query #{i}: Ruby raised #{act['error']}"
      assert_equal exp["results"].map { |r| r["ref"] }, act["results"].map { |r| r["ref"] }, "#{context} query #{i} order"
      exp["results"].zip(act["results"]).each do |e, a|
        assert_in_delta e["score"], a["score"], 1e-12, "#{context} query #{i} score #{e['ref']}"
        assert_equal e["matchData"], a["matchData"], "#{context} query #{i} matchData #{e['ref']}"
      end
    end
  end

  def scenarios_for(seed, count)
    rng = Random.new(seed)
    Array.new(count) { random_scenario(rng) }
  end

  def check_scenarios(scenarios, label)
    expected = run_js(scenarios)
    loads = []
    scenarios.each_with_index do |scenario, i|
      index = build_ruby(Marshal.load(Marshal.dump(scenario)))
      json = index.to_json
      assert_equal expected[i]["index"], json, "#{label} scenario #{i}: index JSON"
      assert_same_queries(expected[i]["queries"], ruby_queries(index, scenario["queries"]), "#{label} scenario #{i}")

      # Ruby reads the index lunr.js wrote and answers the same.
      loaded = Lunrjs::Index.load(expected[i]["index"])
      assert_equal expected[i]["index"], loaded.to_json, "#{label} scenario #{i}: load round trip"
      assert_same_queries(expected[i]["queries"], ruby_queries(loaded, scenario["queries"]), "#{label} scenario #{i} loaded")
      loads << { "load" => json, "queries" => scenario["queries"] }
    end

    # lunr.js reads the index Ruby wrote and answers the same.
    from_js = run_js(loads)
    loads.each_with_index do |l, i|
      assert_equal l["load"], from_js[i]["roundtrip"], "#{label} scenario #{i}: JS round trip"
      assert_equal expected[i]["queries"], from_js[i]["queries"], "#{label} scenario #{i}: JS on Ruby's index"
    end
  end

  def test_random_indexes_and_queries
    check_scenarios(scenarios_for(1, 60), "seed 1")
  end

  def test_more_random_indexes_and_queries
    check_scenarios(scenarios_for(2024, 60), "seed 2024")
  end

  def test_seed_sweep
    [3, 4, 5, 99].each { |seed| check_scenarios(scenarios_for(seed, 40), "seed #{seed}") }
  end

  def test_larger_index
    rng = Random.new(7)
    scenario = random_scenario(rng)
    scenario["docs"] = Array.new(300) do |i|
      { "doc" => { "id" => i, "title" => sentence(rng, 1, 6), "body" => sentence(rng, 5, 40),
                   "tags" => Array.new(rng.rand(0..3)) { WORDS.sample(random: rng) } } }
    end
    scenario["fields"] = [{ "name" => "title", "boost" => 10 }, { "name" => "body" }, { "name" => "tags" }]
    scenario["whitelist"] = ["position"]
    scenario["queries"] = Array.new(60) { random_query(rng, %w[title body tags]) }
    check_scenarios([scenario], "large")
  end
end
