# Libraries the host vendors for marzi widgets. marzi puts a library's source
# inline in the widget's frame when the widget declares it; the frame never
# fetches anything. The text runs inside the jail, with no more authority than
# the widget itself.
#
# `theme` is not listed here: the host gives it to every widget.
module Marzi
  class Library < Data.define(:name, :label, :asset, :global, :version, :license)
    ALL = [
      # vendor/javascript/chart.umd.js is npm chart.js@4.5.1 dist/chart.umd.js, unchanged
      # (sha256 ecc3cd1eeb8c34d2178e3f59fd63ec5a3d84358c11730af0b9958dc886d7652a).
      new(name: "chartjs", label: "Chart.js", asset: "chart.umd.js", global: "Chart", version: "4.5.1", license: "MIT")
    ].index_by(&:name).freeze

    class << self
      def all
        ALL.values
      end

      def names
        ALL.keys
      end

      def find(name)
        ALL[name.to_s]
      end
    end
  end
end
