# Optional helper. PLANTED: reads two settings nobody documented.
to = ENV["REPORT_TO"]
from = ENV.fetch("REPORT_FROM")
puts "#{from} -> #{to}"
