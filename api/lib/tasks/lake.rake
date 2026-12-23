# typed: false
# frozen_string_literal: true

namespace :lake do
  desc "Write a batch and manifest for every import that wrote orders and is not exported yet"
  task export: :environment do
    Imports::LakeExport.pending.each { |path| $stdout.write("#{path}\n") }
  end

  desc "Ids of the sources that have orders"
  task sources: :environment do
    $stdout.write(Records::Export.source_ids.join(" "), "\n")
  end

  desc "Row count and order-independent checksum of a source's orders, to compare with the lake"
  task :checksum, [:source_id] => :environment do |_task, args|
    count, sum = Imports::LakeExport.source_checksum(Integer(args.fetch(:source_id)))
    $stdout.write(JSON.generate("rows" => count, "checksum" => sum.to_s), "\n")
  end
end
