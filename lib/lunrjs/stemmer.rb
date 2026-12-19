# frozen_string_literal: true

module Lunrjs
  # The Porter stemmer exactly as lunr.js 2.3.9 has it, so that a word stems
  # to the same term in Ruby and in the browser.
  module PorterStemmer
    STEP2 = {
      "ational" => "ate", "tional" => "tion", "enci" => "ence", "anci" => "ance",
      "izer" => "ize", "bli" => "ble", "alli" => "al", "entli" => "ent",
      "eli" => "e", "ousli" => "ous", "ization" => "ize", "ation" => "ate",
      "ator" => "ate", "alism" => "al", "iveness" => "ive", "fulness" => "ful",
      "ousness" => "ous", "aliti" => "al", "iviti" => "ive", "biliti" => "ble",
      "logi" => "log"
    }.freeze

    STEP3 = {
      "icate" => "ic", "ative" => "", "alize" => "al", "iciti" => "ic",
      "ical" => "ic", "ful" => "", "ness" => ""
    }.freeze

    # JavaScript's "." (no line terminators).
    DOT = "[^\\n\\r\\u2028\\u2029]"
    C1 = "[^aeiou]"
    V1 = "[aeiouy]"
    CS = "#{C1}[^aeiouy]*"
    VS = "#{V1}[aeiou]*"

    RE_MGR0 = /\A(#{CS})?#{VS}#{CS}/.freeze
    RE_MEQ1 = /\A(#{CS})?#{VS}#{CS}(#{VS})?\z/.freeze
    RE_MGR1 = /\A(#{CS})?#{VS}#{CS}#{VS}#{CS}/.freeze
    RE_S_V = /\A(#{CS})?#{V1}/.freeze

    RE_1A = /\A(#{DOT}+?)(ss|i)es\z/.freeze
    RE2_1A = /\A(#{DOT}+?)([^s])s\z/.freeze
    RE_1B = /\A(#{DOT}+?)eed\z/.freeze
    RE2_1B = /\A(#{DOT}+?)(ed|ing)\z/.freeze
    RE_1B_2 = /#{DOT}\z/.freeze
    RE2_1B_2 = /(at|bl|iz)\z/.freeze
    RE3_1B_2 = /([^aeiouylsz])\1\z/.freeze
    RE4_1B_2 = /\A#{CS}#{V1}[^aeiouwxy]\z/.freeze
    RE_1C = /\A(#{DOT}+?[^aeiou])y\z/.freeze
    RE_2 = /\A(#{DOT}+?)(ational|tional|enci|anci|izer|bli|alli|entli|eli|ousli|ization|ation|ator|alism|iveness|fulness|ousness|aliti|iviti|biliti|logi)\z/.freeze
    RE_3 = /\A(#{DOT}+?)(icate|ative|alize|iciti|ical|ful|ness)\z/.freeze
    RE_4 = /\A(#{DOT}+?)(al|ance|ence|er|ic|able|ible|ant|ement|ment|ent|ou|ism|ate|iti|ous|ive|ize)\z/.freeze
    RE2_4 = /\A(#{DOT}+?)(s|t)(ion)\z/.freeze
    RE_5 = /\A(#{DOT}+?)e\z/.freeze
    RE_5_1 = /ll\z/.freeze
    RE3_5 = /\A#{CS}#{V1}[^aeiouwxy]\z/.freeze

    module_function

    def stem(word)
      w = Util.to_units(word) # one character per JavaScript code unit
      return word if w.length < 3

      firstch = w[0]
      w = "Y#{w[1..]}" if firstch == "y"

      if (m = RE_1A.match(w)) || (m = RE2_1A.match(w))
        w = m[1] + m[2]
      end

      if (m = RE_1B.match(w))
        w = w.sub(RE_1B_2, "") if RE_MGR0.match?(m[1])
      elsif (m = RE2_1B.match(w))
        stem = m[1]
        if RE_S_V.match?(stem)
          w = stem
          if RE2_1B_2.match?(w) then w += "e"
          elsif RE3_1B_2.match?(w) then w = w.sub(RE_1B_2, "")
          elsif RE4_1B_2.match?(w) then w += "e"
          end
        end
      end

      w = "#{m[1]}i" if (m = RE_1C.match(w))

      if (m = RE_2.match(w)) && RE_MGR0.match?(m[1])
        w = m[1] + STEP2[m[2]]
      end

      if (m = RE_3.match(w)) && RE_MGR0.match?(m[1])
        w = m[1] + STEP3[m[2]]
      end

      if (m = RE_4.match(w))
        w = m[1] if RE_MGR1.match?(m[1])
      elsif (m = RE2_4.match(w))
        stem = m[1] + m[2]
        w = stem if RE_MGR1.match?(stem)
      end

      if (m = RE_5.match(w))
        stem = m[1]
        w = stem if RE_MGR1.match?(stem) || (RE_MEQ1.match?(stem) && !RE3_5.match?(stem))
      end

      w = w.sub(RE_1B_2, "") if RE_5_1.match?(w) && RE_MGR1.match?(w)

      w = "y#{w[1..]}" if firstch == "y"
      Util.from_units(w)
    end
  end

  # Stems are cached, because the same words come up again and again.
  STEM_CACHE = {}
  STEM_CACHE_LIMIT = 100_000
  STEMMER = lambda do |token|
    token.update do |s|
      STEM_CACHE.fetch(s) do
        STEM_CACHE.clear if STEM_CACHE.size >= STEM_CACHE_LIMIT
        STEM_CACHE[s.frozen? ? s : s.dup.freeze] = PorterStemmer.stem(s)
      end
    end
  end
  Pipeline.register_function(STEMMER, "stemmer")
end
