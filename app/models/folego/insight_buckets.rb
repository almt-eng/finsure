# Buckets an amount on a ~10% logarithmic scale, so an insight's metadata
# only changes (and resurfaces it) when the amount moves materially.
module Folego::InsightBuckets
  def self.bucket(amount)
    value = amount.to_d.abs
    return 0 if value < 1

    (Math.log(value.to_f) / Math.log(1.1)).floor
  end
end
