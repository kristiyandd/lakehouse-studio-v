# typed: false
# frozen_string_literal: true

require "rails_helper"

RSpec.describe Imports::LakeExport, type: :request do
  let(:user) { create(:user) }
  let(:source) { create(:source, user_id: user.id) }
  let(:dir) { Pathname(Dir.mktmpdir) }
  let(:apply_upload) do
    lambda do |body|
      text = "external_id,ordered_at,customer_email,customer_name,amount,currency\n#{body}"
      perform_enqueued_jobs { upload(source, text, name: "#{text.hash}.csv") }
      id = response.parsed_body["id"]
      perform_enqueued_jobs { post "/api/v1/imports/#{id}/apply", headers: SignIn::ORIGIN }
      Imports::Import.find(id)
    end
  end
  let(:read_batch) do
    lambda do |manifest|
      Zlib::GzipReader.open(dir.join(manifest["data"]).to_s) { |gz| gz.each_line.map { |l| JSON.parse(l) } }
    end
  end

  before { sign_in(user) }

  RSpec::Matchers.define_negated_matcher :not_eq, :eq
  after { FileUtils.rm_rf(dir) }

  it "writes the applied orders with a manifest that adds up" do
    import = apply_upload.call("E-1,2026-01-02,ann@b.co,Ann Lee,1.10,EUR\nE-2,2026-01-03,bo@b.co,Bo,2.20,EUR\n")
    manifest = JSON.parse(described_class.write(import, dir:).read)
    rows = read_batch.call(manifest)

    expect(manifest).to include("schema_version" => 1, "import_id" => import.id, "rows" => 2, "created" => 2)
    expect(manifest["checksum"]).to eq(rows.sum { |r| described_class.row_hash(r["external_id"], r["digest"]) }.to_s)
    expect(manifest["data_sha256"]).to eq(Digest::SHA256.file(dir.join(manifest["data"])).hexdigest)
    expect(rows.map { |r| r.values_at("external_id", "amount") }).to eq([%w[E-1 1.1000], %w[E-2 2.2000]])
  end

  it "replaces the email with a keyed hash and leaves the name out" do
    import = apply_upload.call("E-1,2026-01-02,ann@b.co,Ann Lee,1.10,EUR\n")
    manifest = JSON.parse(described_class.write(import, dir:).read)

    expect(dir.children.map { |path| path.extname == ".gz" ? Zlib.gunzip(path.binread) : path.read }.join)
      .not_to include("ann@b.co", "Ann Lee")
    expect(read_batch.call(manifest).first["customer_key"]).to match(/\A\h{64}\z/)
  end

  it "writes an import once and skips one that wrote nothing" do
    import = apply_upload.call("E-1,2026-01-02,ann@b.co,Ann,1.10,EUR\n")
    first = described_class.write(import, dir:)
    before_mtime = first.mtime
    expect(described_class.pending).to be_empty
    expect(described_class.write(import.reload, dir:)).to eq(first)
    expect(first.mtime).to eq(before_mtime)

    import.update!(applied_seq: nil, exported_at: nil)
    expect(described_class.write(import, dir: Pathname(Dir.mktmpdir))).to be_nil
  end

  it "exports what a failed import wrote, marked as not reconciled" do
    import = apply_upload.call("E-1,2026-01-02,ann@b.co,Ann,1.10,EUR\n")
    import.update!(status: :failed, reconciliation: nil, exported_at: nil)
    manifest = JSON.parse(described_class.write(import, dir:).read)
    expect(manifest).to include("rows" => 1, "reconciled" => false, "applied_seq" => import.applied_seq)
  end

  it "keys the digest so a guessed email cannot be checked against it" do
    import = apply_upload.call("E-1,2026-01-02,ann@b.co,Ann,1.10,EUR\n")
    exported = read_batch.call(JSON.parse(described_class.write(import, dir:).read)).sole["digest"]
    stored = Records::Catalog.orders(user_id: user.id, source_id: source.id, before: nil).first.sole.digest
    expect(exported).to match(/\A\h{64}\z/).and(not_eq(stored))
  end

  it "hashes a row the same way as the Spark side, bytes and all" do
    expect(described_class.row_hash("Ж-ä1", "a" * 64)).to eq(487_027_192_546_277_264)
  end

  it "gives one customer the same key in every batch and matches the source checksum" do
    first = apply_upload.call("E-1,2026-01-02,ann@b.co,Ann,1.10,EUR\n")
    second = apply_upload.call("E-1,2026-01-02,ann@b.co,Ann,1.10,EUR\nE-2,2026-01-03,ann@b.co,Ann,5.00,EUR\n")
    keys = [first, second].flat_map { |i| read_batch.call(JSON.parse(described_class.write(i, dir:).read)) }
                          .pluck("customer_key")
    expect(keys.uniq.size).to eq(1)

    exported = [first, second].sum do |import|
      JSON.parse(dir.join("import-#{import.id}.manifest.json").read)["checksum"].to_i
    end
    expect(described_class.source_checksum(source.id)).to eq([2, exported])
  end
end
