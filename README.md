# lunrjs

[![CI](https://github.com/Abdulmoueed6Alvi/ruby-lunrjs/actions/workflows/ci.yml/badge.svg)](https://github.com/Abdulmoueed6Alvi/ruby-lunrjs/actions/workflows/ci.yml)

Build and search [lunr.js](https://lunrjs.com) indexes in pure Ruby. No Node.js, no ExecJS.

lunr.js is a common way to add search to a static site: the site builds an index once, and the
browser loads it and searches it. Ruby site tools (Jekyll, Middleman, Bridgetown, Rails) have had
to run lunr.js through Node.js or ExecJS to build that index. This gem is a port of lunr.js 2.3.9.
It writes the same index JSON, byte for byte, so `lunr.Index.load` in the browser reads an index
built in Ruby. It can also search the index in Ruby, with the same results and scores as lunr.js.

## Install

```sh
gem install lunrjs
```

or in a Gemfile:

```ruby
gem "lunrjs"
```

Ruby 3.0 or newer. No runtime dependencies.

## Quick start

```ruby
require "lunrjs"

docs = [
  { "id" => 1, "title" => "Watering plants", "body" => "Water garden plants early in the morning." },
  { "id" => 2, "title" => "Starting seeds", "body" => "Plant seeds indoors six weeks before the last frost." }
]

index = Lunrjs.build do |b|
  b.ref "id"
  b.field "title", boost: 10
  b.field "body"
  docs.each { |doc| b.add(doc) }
end

index.search("plant").map(&:ref)   # => ["1", "2"]
index.search("water*").first.score # => 2.024
```

`Lunrjs.build` uses lunr's default pipeline: lower case, trimming, English stop words and the Porter
stemmer, so "planting" finds "plants".

## Use the index in the browser

Save the index from Ruby:

```ruby
File.write("search-index.json", index.to_json) # the same text as JSON.stringify(idx) in lunr.js
```

and load it with lunr.js 2.3.9 in the page:

```html
<script src="https://unpkg.com/lunr@2.3.9/lunr.min.js"></script>
<script>
  fetch("/search-index.json")
    .then((r) => r.json())
    .then((data) => {
      const index = lunr.Index.load(data);
      console.log(index.search("plant"));
    });
</script>
```

`examples/build_index.rb` indexes a folder of Markdown files and `examples/search.html` is a small
search page for that index.

## Load an index made by lunr.js

```ruby
index = Lunrjs::Index.load(File.read("search-index.json")) # a JSON string or a parsed Hash
index.search("garden")
```

## Searching

`search` takes lunr's query syntax and returns `Lunrjs::Result` objects, best first:

| Query | Meaning |
| --- | --- |
| `plant water` | either term |
| `+plant -water` | must have "plant", must not have "water" |
| `title:plant` | only in the title field |
| `pla*`, `*ing` | wildcards (no stemming) |
| `plnat~1` | up to one edit away |
| `plant^10 water` | "plant" counts ten times as much |
| `\:` | a literal special character |

```ruby
result = index.search("plant").first
result.ref        # => "1"
result.score      # => 1.482
result.match_data.metadata # => { "plant" => { "title" => {}, "body" => {} } }
result.to_h       # the same shape lunr.js returns
```

A query that lunr.js cannot parse raises `Lunrjs::QueryParseError`, with the same message and the
same `start` and `finish` positions.

To build a query in code, use `query`:

```ruby
index.query do |q|
  q.term("plant", fields: ["title"], boost: 10)
  q.term("water", presence: :required)          # or Lunrjs::Query::REQUIRED
  q.term("seed", wildcard: :trailing)           # :leading, :trailing or :both
  q.term("frost", edit_distance: 1)
  q.term("indoors", use_pipeline: false)        # skip stemming for this term
end
```

## Building options

```ruby
Lunrjs.build do |b|
  b.ref "slug"                                   # the ref field (default "id"); refs come back as strings
  b.field "title", boost: 10
  b.field "author", extractor: ->(doc) { doc["author"]["name"] }
  b.metadata_whitelist = ["position"]            # keep match positions (UTF-16 offsets, as in lunr.js)
  b.b(0.75)                                      # field length normalisation, 0 to 1
  b.k1(1.2)                                      # term frequency saturation
  b.add(doc, boost: 2)                           # document boost
end
```

Documents can be hashes with string or symbol keys, or objects that respond to the field names.

### Pipeline functions and plugins

A pipeline function takes a `Lunrjs::Token` and returns a token, an array of tokens, or `nil` to
drop it. Register it with the label lunr.js uses for it, so the index can be loaded in the browser
(where a function with the same label must be registered too):

```ruby
fold = ->(token) { token.update { |s| s.tr("äöü", "aou") } }
Lunrjs::Pipeline.register_function(fold, "fold")

plugin = ->(builder) do
  builder.pipeline.before(Lunrjs::STEMMER, fold)
  builder.search_pipeline.before(Lunrjs::STEMMER, fold)
end

Lunrjs.build do |b|
  b.use(plugin)
  # ...
end
```

`Lunrjs::Builder.new` gives an empty pipeline, like `new lunr.Builder` in JavaScript.

## Compatibility

The tests build hundreds of random indexes (with Unicode text, emoji, numbers, odd refs and field
names, boosts and the position whitelist) and run thousands of random queries, in this gem and in
lunr.js 2.3.9 on Node.js. They check that:

- the index JSON is the same text,
- results come back in the same order with the same scores and match metadata, or with the same
  parse error,
- each side loads the other's index and gets the same results.

To keep that promise, the gem keeps lunr.js's behaviour, including the odd parts: an empty query
returns every document with a score of 0, a token made only of punctuation is indexed as an empty
term, and positions count UTF-16 code units.

## Limits

- English only. The lunr-languages plugins (stemmers for other languages) are not ported.
- Speed: building is about 4 times slower than lunr.js on Node.js, and searching about 3 times
  slower (5,000 documents of 60 words: 1.9 s to build, about 0.1 s for a fuzzy plus wildcard query).
  That is fine for building a site's index, but not for very large collections.

## Development

```sh
bundle install
(cd test/js && npm install)   # lunr.js 2.3.9 for the compatibility tests
bundle exec rake test
```

Without Node.js the compatibility tests are skipped; set `LUNRJS_REQUIRE_JS=1` to make them fail
instead.

## License

MIT. lunr.js is copyright Oliver Nightingale and released under the MIT license; see LICENSE.
