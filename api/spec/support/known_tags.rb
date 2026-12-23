# typed: false
# frozen_string_literal: true

module KnownTags
  ALLOWED = %i[
    type file_path line_number location absolute_file_path rerun_file_path scoped_id
    block description full_description described_class example_group description_args
    execution_result last_run_status shared_group_inclusion_backtrace skip pending aggregate_failures
    db slow concurrency property focus swagger_doc operation response_code_ok
    path_item response document openapi_spec parent_example_group rswag
  ].to_set.freeze

  def self.check!(metadata, where)
    unknown = metadata.select { |key, value| value == true && ALLOWED.exclude?(key) }.keys
    raise ArgumentError, "Unknown RSpec tag(s) #{unknown.inspect} in #{where}" if unknown.any?
  end
end

RSpec.configure do |config|
  config.before(:suite) do
    RSpec.world.all_example_groups.each do |group|
      group.descendants.each do |child|
        KnownTags.check!(child.metadata, child.location)
        child.examples.each { |example| KnownTags.check!(example.metadata, example.location) }
      end
    end
  end
end
