# typed: true
# frozen_string_literal: true

module Imports
  class ApplyJob < StageJob
    def perform(_import_id)
      guarded(%w[applying], hold: :claim) do
        apply = Apply.new(@import)
        next apply.inspect_again if apply.stale?

        step(:reset) { apply.reset }
        step(:write) { |step| apply.run(after_line: step.cursor.to_i) { |line| step.set!(line) } }
        step(:finish) { apply.finish }
      end
    end
  end
end
