# frozen_string_literal: true

source "https://rubygems.org"

gemspec

group :development, :test do
  gem "aigcm"
  gem "debug_me"
  gem "irb"
  gem "ruby_llm", "~> 2.2.3" # 2.3.0's own claude_code provider does not work on macOS yet (crmne/ruby_llm#2115)
  gem "webrick" # webhook receiver in examples/06_push_notifications
end
