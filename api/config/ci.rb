# typed: false
# frozen_string_literal: true

CI.run do
  step "Setup", "bin/setup --skip-server"
  step "Style: Ruby", "bin/rubocop"
  step "Types: Sorbet", "bundle exec srb tc"
  step "Types: Tapioca DSL up to date", "bin/tapioca dsl --verify"
  step "Boundaries: Packwerk", "bin/packwerk validate && bin/packwerk check"
  step "Security: Gem audit", "bin/bundler-audit"
  step "Security: Brakeman", "bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error"
  step "Database: consistency", "bundle exec database_consistency"
  step "Tests: RSpec with coverage gate", "COVERAGE=1 bin/rspec"
end
