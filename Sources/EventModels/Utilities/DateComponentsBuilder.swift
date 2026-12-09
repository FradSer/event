import Foundation

/// Builds DateComponents with proper timezone handling
public enum DateComponentsBuilder {
  /// EventKit reads date components that carry no calendar as Gregorian, so
  /// components are always extracted with a Gregorian calendar. `Calendar.current`
  /// follows the user's system calendar instead: on a Buddhist system it turns
  /// 2027 into 2570 and the reminder lands centuries away from the requested day.
  private static func gregorianCalendar(timeZone: TimeZone) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return calendar
  }

  /// Build DateComponents with timezone for timed events
  /// Includes year, month, day, hour, minute, and timeZone components
  public static func build(from date: Date, timeZone: TimeZone = .current) -> DateComponents {
    var components = gregorianCalendar(timeZone: timeZone).dateComponents(
      [.year, .month, .day, .hour, .minute],
      from: date
    )
    components.timeZone = timeZone

    return components
  }

  /// Build DateComponents for all-day events (date only, no time)
  /// Includes only year, month, and day components
  public static func buildAllDay(from date: Date, timeZone: TimeZone = .current) -> DateComponents {
    return gregorianCalendar(timeZone: timeZone).dateComponents(
      [.year, .month, .day],
      from: date
    )
  }

  /// Convert DateComponents to Date with timezone
  public static func toDate(from components: DateComponents, timeZone: TimeZone = .current) -> Date?
  {
    var calendar = Calendar.current
    calendar.timeZone = components.timeZone ?? timeZone

    return calendar.date(from: components)
  }
}
