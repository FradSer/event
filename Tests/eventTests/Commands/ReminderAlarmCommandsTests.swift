import XCTest

@testable import event

/// Tests for the alarm flags on `reminders create` / `reminders update`:
/// parsing of `--alarm` / `--add-alarm` / `--clear-alarms`, negative values and
/// the mutual-exclusion validation on update.
///
/// EventKit writes are not exercised here because they would mutate real
/// reminders.
final class ReminderAlarmCommandsTests: XCTestCase {

  private static let createBase = ["--title", "Test", "--due", "2027-01-01 09:00:00"]

  private static let negativeMessage = "Alarm minutes must be zero or greater."
  private static let exclusiveMessage = "Use only one of --alarm, --add-alarm, or --clear-alarms."

  private func assertUpdateRejects(
    _ arguments: [String], message: String,
    file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertThrowsError(
      try ReminderCommands.Update.parse(["--id", "R1"] + arguments), file: file, line: line
    ) { error in
      XCTAssertEqual(
        ReminderCommands.Update.message(for: error), message, file: file, line: line)
    }
  }

  // MARK: - create --alarm

  func testCreateParsesRepeatedAlarms() throws {
    let cmd = try ReminderCommands.Create.parse(
      Self.createBase + ["--alarm", "0", "--alarm", "60"])
    XCTAssertEqual(cmd.alarm, [0, 60])
  }

  func testCreateDefaultsToNoAlarms() throws {
    let cmd = try ReminderCommands.Create.parse(Self.createBase)
    XCTAssertTrue(cmd.alarm.isEmpty)
  }

  func testCreateRejectsNegativeAlarmMinutes() {
    XCTAssertThrowsError(
      try ReminderCommands.Create.parse(Self.createBase + ["--alarm=-5"])
    ) { error in
      XCTAssertEqual(ReminderCommands.Create.message(for: error), Self.negativeMessage)
    }
  }

  // MARK: - update flag parsing

  func testUpdateMovesAndAddsAnEarlyAlarmInOneCommand() throws {
    let cmd = try ReminderCommands.Update.parse([
      "--id=R1", "--list=Work", "--alarm=0", "--alarm=10080", "--no-shortcuts", "--json",
    ])
    XCTAssertEqual(cmd.list, "Work")
    XCTAssertEqual(cmd.alarm, [0, 10080])
  }

  func testUpdateParsesReplaceAlarms() throws {
    let cmd = try ReminderCommands.Update.parse(["--id", "R1", "--alarm", "5", "--alarm", "30"])
    XCTAssertEqual(cmd.alarm, [5, 30])
    XCTAssertTrue(cmd.addAlarm.isEmpty)
    XCTAssertFalse(cmd.clearAlarms)
  }

  func testUpdateParsesRepeatedAddAlarm() throws {
    let cmd = try ReminderCommands.Update.parse(
      ["--id", "R1", "--add-alarm", "0", "--add-alarm", "30"])
    XCTAssertEqual(cmd.addAlarm, [0, 30])
    XCTAssertTrue(cmd.alarm.isEmpty)
  }

  func testUpdateParsesClearAlarms() throws {
    let cmd = try ReminderCommands.Update.parse(["--id", "R1", "--clear-alarms"])
    XCTAssertTrue(cmd.clearAlarms)
  }

  func testUpdateDefaultsToNoAlarmChange() throws {
    let cmd = try ReminderCommands.Update.parse(["--id", "R1"])
    XCTAssertTrue(cmd.alarm.isEmpty)
    XCTAssertTrue(cmd.addAlarm.isEmpty)
    XCTAssertFalse(cmd.clearAlarms)
  }

  // MARK: - update validation

  func testUpdateRejectsNegativeAlarmMinutes() {
    assertUpdateRejects(["--alarm=-5"], message: Self.negativeMessage)
    assertUpdateRejects(["--add-alarm=-5"], message: Self.negativeMessage)
  }

  func testUpdateRejectsTwoAlarmModes() {
    assertUpdateRejects(["--alarm", "15", "--add-alarm", "30"], message: Self.exclusiveMessage)
    assertUpdateRejects(["--alarm", "15", "--clear-alarms"], message: Self.exclusiveMessage)
    assertUpdateRejects(["--add-alarm", "30", "--clear-alarms"], message: Self.exclusiveMessage)
  }
}
