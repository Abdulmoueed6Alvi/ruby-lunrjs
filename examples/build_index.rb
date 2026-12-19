# frozen_string_literal: true

# Builds a lunr.js search index for a folder of Markdown files, with no
# Node.js. Writes search-index.json (the index) and search-docs.json (titles
# and URLs to show with the results), which examples/search.html loads.
#
#   ruby examples/build_index.rb path/to/posts out_dir
require "json"
require_relative "../lib/lunrjs"

source = ARGV[0] || File.join(__dir__, "posts")
out_dir = ARGV[1] || __dir__

docs = Dir[File.join(source, "**/*.md")].sort.map do |path|
  text = File.read(path)
  title = text[/^#\s+(.+)$/, 1] || File.basename(path, ".md")
  slug = File.basename(path, ".md")
  { "id" => slug, "url" => "/#{slug}/", "title" => title, "body" => text.gsub(/[#*_`>\[\]()]/, " ") }
end

index = Lunrjs.build do |b|
  b.ref "id"
  b.field "title", boost: 10
  b.field "body"
  b.metadata_whitelist = ["position"]
  docs.each { |doc| b.add(doc) }
end

File.write(File.join(out_dir, "search-index.json"), index.to_json)
File.write(File.join(out_dir, "search-docs.json"),
           JSON.generate(docs.to_h { |d| [d["id"], { "title" => d["title"], "url" => d["url"] }] }))
puts "Indexed #{docs.length} documents into #{File.join(out_dir, 'search-index.json')}"
