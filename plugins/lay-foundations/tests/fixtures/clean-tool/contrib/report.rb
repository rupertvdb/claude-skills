# Optional helper: prints how many notes there are.
file = ENV["NOTES_FILE"] || "notes.txt"
token = ENV.fetch("NOTES_TOKEN", nil)
puts File.exist?(file) ? File.readlines(file).size : 0
puts token.nil? ? "offline" : "sync on"
