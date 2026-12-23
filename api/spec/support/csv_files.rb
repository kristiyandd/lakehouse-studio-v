# typed: false
# frozen_string_literal: true

module CsvFiles
  def csv_file(text, encoding: "UTF-8", bom: false)
    file = Tempfile.create(["import", ".csv"], binmode: true)
    file.write("\xEF\xBB\xBF".b) if bom
    file.write(text.encode(encoding))
    file.close
    csv_paths << file.path
    file.path
  end

  def csv_paths
    @csv_paths ||= []
  end
end

RSpec.configure do |config|
  config.include CsvFiles
  config.after { csv_paths.each { |path| FileUtils.rm_f(path) } }
end
