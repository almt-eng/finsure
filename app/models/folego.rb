# Namespace for the Fôlego planner, a fork-only feature set. Everything it
# stores lives in folego_* tables so merges from upstream Sure stay clean.
module Folego
  def self.table_name_prefix
    "folego_"
  end
end
