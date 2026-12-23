# typed: strict
# frozen_string_literal: true

module PrometheusText
  extend T::Sig

  CONTENT_TYPE = "text/plain; version=0.0.4; charset=utf-8"

  Labels = T.type_alias { T::Hash[Symbol, String] }
  Sample = T.type_alias { [Labels, Numeric] }

  class Family < T::Struct
    const :name, String
    const :help, String
    const :type, String
    const :samples, T::Array[Sample]
  end

  sig { params(families: T::Array[Family]).returns(String) }
  def self.render(families)
    families.flat_map { |family| lines(family) }.join("\n") << "\n"
  end

  sig { params(family: Family).returns(T::Array[String]) }
  def self.lines(family)
    head = ["# HELP #{family.name} #{family.help}", "# TYPE #{family.name} #{family.type}"]
    head + family.samples.map { |labels, value| "#{family.name}#{label_text(labels)} #{number(value)}" }
  end
  private_class_method :lines

  sig { params(labels: Labels).returns(String) }
  def self.label_text(labels)
    return "" if labels.empty?

    pairs = labels.map { |key, value| "#{key}=\"#{value.gsub("\\", "\\\\\\\\").gsub('"', '\\"').gsub("\n", '\\n')}\"" }
    "{#{pairs.join(",")}}"
  end
  private_class_method :label_text

  sig { params(value: Numeric).returns(String) }
  def self.number(value)
    value.is_a?(Integer) ? value.to_s : format("%.3f", value)
  end
  private_class_method :number
end
