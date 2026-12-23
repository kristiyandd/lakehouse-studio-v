# typed: false
# frozen_string_literal: true

require "simplecov"
SimpleCov.start "rails" do
  enable_coverage :branch
  minimum_coverage line: 90, branch: 85 if ENV["COVERAGE"] == "1"
  skip %w[/spec/ /config/ /db/ /sorbet/ /vendor/]
end

require_relative "support/known_tags"

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
    expectations.syntax = :expect
  end
  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
    mocks.verify_doubled_constant_names = true
  end
  config.shared_context_metadata_behavior = :apply_to_host_groups
  config.disable_monkey_patching!
  config.fail_if_no_examples = true
  config.raise_errors_for_deprecations!
  config.raise_on_warning = true
  config.example_status_persistence_file_path = "tmp/rspec-examples.txt"
  config.order = :random
  Kernel.srand config.seed
  config.default_formatter = "doc" if config.files_to_run.one?
  config.profile_examples = 5
end
