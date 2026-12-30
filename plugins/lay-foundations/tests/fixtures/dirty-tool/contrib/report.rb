# Optional helper: prints who the weekly report goes to.
to = ENV["REPORT_TO"]
from = ENV.fetch("REPORT_FROM")
puts "#{from} -> #{to}"
