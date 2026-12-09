import Foundation

// MARK: - Date Formatter Extensions

extension DateFormatter {
  /// Standard date-time formatter: yyyy-MM-dd HH:mm:ss
  ///
  /// Pinned to the Gregorian calendar: every date string the CLI reads or
  /// writes is a Gregorian wall-clock value (`DateValidator` parses them that
  /// way), and the default calendar would render the user's system calendar's
  /// year instead — 2026 as 2569 on a Buddhist system.
  public static let eventDateTime: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    formatter.timeZone = .current
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    return formatter
  }()

  /// Date-only formatter: yyyy-MM-dd
  public static let eventDate: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.timeZone = .current
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    return formatter
  }()

}

// MARK: - Date Parsing Utilities

extension Date {
  /// Parse date from string in format "yyyy-MM-dd HH:mm:ss" with validation
  public static func validated(
    dateTimeString: String,
    timeZone: TimeZone = .current
  ) throws -> Date {
    return try DateValidator.validateDateTime(dateTimeString, timeZone: timeZone)
  }

  /// Parse date from string in format "yyyy-MM-dd" with validation
  public static func validated(dateString: String) throws -> Date {
    return try DateValidator.validateDate(dateString)
  }

  /// Check if string is in all-day format (yyyy-MM-dd)
  private static let allDayValidator: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.locale = Locale(identifier: "en_US_POSIX")
    return formatter
  }()

  public static func isAllDayFormat(_ string: String) -> Bool {
    let trimmed = string.trimmingCharacters(in: .whitespaces)

    guard trimmed.count == 10 && !trimmed.contains(":") else {
      return false
    }

    guard let date = allDayValidator.date(from: trimmed) else {
      return false
    }

    return allDayValidator.string(from: date) == trimmed
  }

  /// Parse date from string in format "yyyy-MM-dd HH:mm:ss"
  @available(*, deprecated, message: "Use validated(dateTimeString:) instead")
  public static func from(dateTimeString: String) -> Date? {
    return DateFormatter.eventDateTime.date(from: dateTimeString)
  }

  /// Parse date from string in format "yyyy-MM-dd"
  @available(*, deprecated, message: "Use validated(dateString:) instead")
  public static func from(dateString: String) -> Date? {
    return DateFormatter.eventDate.date(from: dateString)
  }
}
