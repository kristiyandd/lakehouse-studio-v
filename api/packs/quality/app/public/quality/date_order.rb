# typed: strict
# frozen_string_literal: true

module Quality
  class DateOrder < T::Enum
    enums do
      DayFirst = new("dmy")
      MonthFirst = new("mdy")
      Iso = new("ymd")
      Unknown = new("unknown")
    end
  end
end
