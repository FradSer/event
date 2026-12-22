#if canImport(EventKit)

  import EventKit
  import EventModels
  import XCTest

  @testable import event

  /// Time-based alarm helpers, exercised on unsaved reminders so no real data is
  /// read or written.
  final class EKReminderTimeAlarmsTests: XCTestCase {

    private let eventStore = EKEventStore()

    private func makeReminder(hour: Int? = 9) -> EKReminder {
      let reminder = EKReminder(eventStore: eventStore)
      reminder.dueDateComponents = DateComponents(
        calendar: Calendar(identifier: .gregorian),
        year: 2027, month: 1, day: 1, hour: hour, minute: hour == nil ? nil : 0)
      return reminder
    }

    private func makeLocationAlarm() -> EKAlarm {
      let alarm = EKAlarm()
      alarm.structuredLocation = EKStructuredLocation(title: "Home")
      alarm.proximity = .enter
      return alarm
    }

    private func timeOffsets(_ reminder: EKReminder) -> [TimeInterval] {
      (reminder.alarms ?? []).filter { $0.structuredLocation == nil }
        .map { $0.relativeOffset }.sorted()
    }

    private func locationCount(_ reminder: EKReminder) -> Int {
      (reminder.alarms ?? []).filter { $0.structuredLocation != nil }.count
    }

    private func assertInvalidInput(
      _ expression: @autoclosure () throws -> Void,
      file: StaticString = #filePath, line: UInt = #line
    ) {
      XCTAssertThrowsError(try expression(), file: file, line: line) { error in
        guard case EventCLIError.invalidInput(let message) = error else {
          return XCTFail("Expected invalidInput, got \(error)", file: file, line: line)
        }
        XCTAssertEqual(
          message, "An alarm needs a due date with a time; set --due \"yyyy-MM-dd HH:mm:ss\".",
          file: file, line: line)
      }
    }

    // MARK: - set

    func testSetAddsRelativeOffsetsAndSkipsDuplicates() throws {
      let reminder = makeReminder()
      try reminder.setTimeAlarms(minutesBeforeDue: [0, 60, 60])
      XCTAssertEqual(timeOffsets(reminder), [-3600, 0])
      XCTAssertEqual(reminder.alarms?.filter { $0.absoluteDate != nil }.count, 0)
    }

    func testSetReplacesRelativeAndAbsoluteAlarms() throws {
      let reminder = makeReminder()
      reminder.addAlarm(EKAlarm(relativeOffset: -600))
      reminder.addAlarm(EKAlarm(absoluteDate: Date(timeIntervalSince1970: 1_800_000_000)))
      try reminder.setTimeAlarms(minutesBeforeDue: [5])
      XCTAssertEqual(timeOffsets(reminder), [-300])
      XCTAssertEqual(reminder.alarms?.count, 1)
      XCTAssertNil(reminder.alarms?.first?.absoluteDate)
    }

    func testSetKeepsLocationAlarm() throws {
      let reminder = makeReminder()
      reminder.addAlarm(makeLocationAlarm())
      try reminder.setTimeAlarms(minutesBeforeDue: [15])
      XCTAssertEqual(locationCount(reminder), 1)
      XCTAssertEqual(timeOffsets(reminder), [-900])
    }

    func testSetEmptyClearsWithoutDueDate() throws {
      let reminder = EKReminder(eventStore: eventStore)
      reminder.addAlarm(EKAlarm(relativeOffset: -600))
      try reminder.setTimeAlarms(minutesBeforeDue: [])
      XCTAssertEqual(timeOffsets(reminder), [])
    }

    func testSetRequiresTimedDueDateAndLeavesAlarmsAlone() {
      for reminder in [EKReminder(eventStore: eventStore), makeReminder(hour: nil)] {
        reminder.addAlarm(EKAlarm(relativeOffset: -600))
        assertInvalidInput(try reminder.setTimeAlarms(minutesBeforeDue: [0]))
        XCTAssertEqual(timeOffsets(reminder), [-600])
      }
    }

    func testSetHandlesHugeMinutesWithoutTrapping() throws {
      let reminder = makeReminder()
      try reminder.setTimeAlarms(minutesBeforeDue: [Int.max])
      XCTAssertEqual(reminder.alarms?.count, 1)
    }

    // MARK: - add

    func testAddSkipsExistingOffset() throws {
      let reminder = makeReminder()
      reminder.addAlarm(EKAlarm(relativeOffset: 0))
      try reminder.addTimeAlarms(minutesBeforeDue: [0])
      XCTAssertEqual(timeOffsets(reminder), [0])
    }

    func testAddKeepsExistingAndSkipsRepeatsInBatch() throws {
      let reminder = makeReminder()
      reminder.addAlarm(EKAlarm(relativeOffset: -600))
      try reminder.addTimeAlarms(minutesBeforeDue: [60, 60])
      XCTAssertEqual(timeOffsets(reminder), [-3600, -600])
    }

    func testAddIgnoresLocationAndAbsoluteAlarmsWhenDeduping() throws {
      let reminder = makeReminder()
      reminder.addAlarm(makeLocationAlarm())
      reminder.addAlarm(EKAlarm(absoluteDate: Date(timeIntervalSince1970: 1_800_000_000)))
      try reminder.addTimeAlarms(minutesBeforeDue: [0])
      XCTAssertEqual(reminder.alarms?.count, 3)
      XCTAssertEqual(locationCount(reminder), 1)
    }

    func testAddRequiresTimedDueDate() {
      for reminder in [EKReminder(eventStore: eventStore), makeReminder(hour: nil)] {
        assertInvalidInput(try reminder.addTimeAlarms(minutesBeforeDue: [0]))
        XCTAssertEqual(reminder.alarms?.count ?? 0, 0)
      }
    }

    func testAddEmptyWithoutDueDateIsNoOp() throws {
      let reminder = EKReminder(eventStore: eventStore)
      try reminder.addTimeAlarms(minutesBeforeDue: [])
      XCTAssertEqual(reminder.alarms?.count ?? 0, 0)
    }

    // MARK: - remove

    func testRemoveKeepsLocationAlarmAndNeedsNoDueDate() {
      let reminder = EKReminder(eventStore: eventStore)
      reminder.addAlarm(makeLocationAlarm())
      reminder.addAlarm(EKAlarm(relativeOffset: -600))
      reminder.addAlarm(EKAlarm(absoluteDate: Date(timeIntervalSince1970: 1_800_000_000)))
      reminder.removeTimeAlarms()
      XCTAssertEqual(reminder.alarms?.count, 1)
      XCTAssertEqual(locationCount(reminder), 1)
    }
  }

#endif
