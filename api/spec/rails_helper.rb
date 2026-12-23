# typed: false
# frozen_string_literal: true

require "spec_helper"
ENV["RAILS_ENV"] = "test"
require_relative "../config/environment"
abort("Specs must run in the test environment, not #{Rails.env}") unless Rails.env.test?
require "rspec/rails"
require "prosopite"

Rails.root.glob("spec/support/**/*.rb").each { |file| require file }

begin
  ActiveRecord::Migration.maintain_test_schema!
rescue ActiveRecord::PendingMigrationError => e
  abort e.to_s.strip
end

Prosopite.raise = true
Prosopite.allow_stack_paths = %w[
  packs/imports/app/domain/imports/apply.rb
  packs/imports/app/jobs/imports/inspect_job.rb
  packs/records/app/public/records/export.rb
]

RSpec.configure do |config|
  config.use_transactional_fixtures = true
  config.infer_spec_type_from_file_location!
  config.filter_rails_from_backtrace!
  config.include FactoryBot::Syntax::Methods
  config.include ActiveSupport::Testing::TimeHelpers

  config.around do |example|
    Prosopite.scan
    example.run
  ensure
    Prosopite.finish
  end
end
