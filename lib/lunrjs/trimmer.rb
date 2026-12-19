# frozen_string_literal: true

module Lunrjs
  # Removes non-word characters (anything but A-Z, a-z, 0-9 and _) from the
  # start and end of each token, like lunr.trimmer.
  TRIMMER = lambda do |token|
    token.update { |s| s.sub(/\A[^A-Za-z0-9_]+/, "").sub(/[^A-Za-z0-9_]+\z/, "") }
  end
  Pipeline.register_function(TRIMMER, "trimmer")
end
