import Foundation
import XCTest

@testable import AppleSyncKit
@testable import EventModels
@testable import EventSync

#if canImport(CryptoKit)
  import CryptoKit
#else
  import Crypto
#endif

final class EventEncryptorTests: XCTestCase {
  private func makeEncryptor() -> EventEncryptor {
    EventEncryptor(encryption: EncryptionService(key: SymmetricKey(size: .bits256)))
  }

  private func makeReminder(
    notes: String?, url: String?, alarms: [Alarm]? = nil, trigger: LocationTrigger? = nil
  ) -> Reminder {
    Reminder(
      id: "r1", title: "Buy milk", isCompleted: false, isFlagged: false, list: "Errands",
      notes: notes, url: url, location: nil, timeZone: "UTC", dueDate: nil, startDate: nil,
      completionDate: nil, creationDate: "2026-01-01", lastModifiedDate: "2026-01-02",
      externalId: nil, priority: 0, alarms: alarms, recurrenceRules: nil, locationTrigger: trigger)
  }

  private func makeEvent(notes: String?, location: String?) -> CalendarEvent {
    CalendarEvent(
      id: "e1", title: "Standup", calendar: "Work", startDate: "2026-01-01 09:00:00",
      endDate: "2026-01-01 09:30:00", isAllDay: false, location: location, notes: notes,
      url: nil, timeZone: "UTC", creationDate: "2026-01-01", lastModifiedDate: "2026-01-02",
      status: nil, availability: nil, alarms: nil, recurrenceRules: nil, attendees: nil)
  }

  // MARK: - Reminders

  func testReminderEncryptSealsSensitiveFieldsAndDecryptsBack() async throws {
    let encryptor = makeEncryptor()
    let reminder = makeReminder(notes: "secret note", url: "https://example.com")

    let encrypted = try await encryptor.encryptReminders([reminder])
    XCTAssertEqual(encrypted.count, 1)
    // Sensitive fields move into the carrier; url is cleared.
    XCTAssertNotEqual(encrypted[0].notes, reminder.notes)
    XCTAssertNil(encrypted[0].url)
    XCTAssertNotNil(EncryptedCarrier.fromJSON(encrypted[0].notes ?? ""))
    // Title and list stay plaintext so reminders remain listable.
    XCTAssertEqual(encrypted[0].title, "Buy milk")
    XCTAssertEqual(encrypted[0].list, "Errands")

    let decrypted = try await encryptor.decryptReminders(encrypted)
    XCTAssertEqual(decrypted[0].notes, "secret note")
    XCTAssertEqual(decrypted[0].url, "https://example.com")
  }

  private let trigger = LocationTrigger(
    title: "Test site", latitude: 12.345, longitude: -45.678, radius: 150, proximity: .leave)

  private func assertNoPublicLocation(
    _ record: Reminder, file: StaticString = #filePath, line: UInt = #line
  ) throws {
    let data = try JSONEncoder().encode(record)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertNil(json["locationTrigger"], file: file, line: line)
    XCTAssertNil(json["alarms"], file: file, line: line)
    XCTAssertNotNil(EncryptedCarrier.fromJSON(record.notes ?? ""), file: file, line: line)
    let wire = String(decoding: data, as: UTF8.self)
    for value in [trigger.title, String(trigger.latitude), String(trigger.longitude)] {
      XCTAssertFalse(wire.contains(value), file: file, line: line)
    }
  }

  func testReminderLocationAndAlarmsAreOnlyInsideTheEncryptedPayload() async throws {
    let encryptor = makeEncryptor()
    let alarms = [
      Alarm.relative(minutesBeforeStart: 30),
      Alarm(relativeOffset: nil, absoluteDate: nil, locationTrigger: trigger, alarmType: nil),
    ]
    let original = makeReminder(notes: "text", url: nil, alarms: alarms, trigger: trigger)
    let sealed = try await encryptor.encryptReminders([original])
    try assertNoPublicLocation(sealed[0])
    let restored = try await encryptor.decryptReminders(sealed)
    XCTAssertEqual(restored[0].locationTrigger, trigger)
    XCTAssertEqual(restored[0].alarms, alarms)
    XCTAssertEqual(restored[0].notes, "text")
  }

  func testStandaloneLocationDoesNotTakeTheEmptyPayloadShortcut() async throws {
    let encryptor = makeEncryptor()
    let original = makeReminder(notes: nil, url: nil, trigger: trigger)
    let sealed = try await encryptor.encryptReminders([original])
    try assertNoPublicLocation(sealed[0])
    let restored = try await encryptor.decryptReminders(sealed)
    XCTAssertEqual(restored[0].locationTrigger, trigger)
    XCTAssertNil(restored[0].notes)
    XCTAssertNil(restored[0].alarms)
  }

  func testLegacyLocationOutsideTheCarrierSurvivesReadAndReencryption() async throws {
    let encryptor = makeEncryptor()
    // A nil optional is omitted from the payload, as in pre-fix v1 carriers.
    let old = try await encryptor.encryptReminders([makeReminder(notes: "old", url: nil)])
    let legacy = makeReminder(notes: old[0].notes, url: nil, trigger: trigger)
    let plaintext = makeReminder(notes: nil, url: nil, trigger: trigger)
    let restored = try await encryptor.decryptReminders([legacy, plaintext])
    XCTAssertEqual(restored[0].notes, "old")
    XCTAssertEqual(restored.map(\.locationTrigger), [trigger, trigger])
    let sealed = try await encryptor.encryptReminders(restored)
    for record in sealed { try assertNoPublicLocation(record) }
    let roundTrip = try await encryptor.decryptReminders(sealed)
    XCTAssertEqual(roundTrip.map(\.locationTrigger), [trigger, trigger])
  }

  func testAuthenticatedLocationTakesPriorityOverLegacyPlaintext() async throws {
    let encryptor = makeEncryptor()
    let original = makeReminder(notes: nil, url: nil, trigger: trigger)
    let sealed = try await encryptor.encryptReminders([original])
    let stale = LocationTrigger(
      title: "Stale", latitude: 1, longitude: 2, radius: 100, proximity: .enter)
    let mixed = makeReminder(notes: sealed[0].notes, url: nil, trigger: stale)
    let restored = try await encryptor.decryptReminders([mixed])
    XCTAssertEqual(restored[0].locationTrigger, trigger)
  }

  func testLegacyCarrierRecoversLocationFromProtectedAlarm() async throws {
    let encryptor = makeEncryptor()
    let alarm = Alarm(
      relativeOffset: nil, absoluteDate: nil, locationTrigger: trigger, alarmType: nil)
    let original = makeReminder(notes: nil, url: nil, alarms: [alarm])
    let sealed = try await encryptor.encryptReminders([original])
    let stale = LocationTrigger(
      title: "Stale", latitude: 1, longitude: 2, radius: 100, proximity: .enter)
    let mixed = makeReminder(notes: sealed[0].notes, url: nil, trigger: stale)
    let restored = try await encryptor.decryptReminders([mixed])
    XCTAssertEqual(restored[0].locationTrigger, trigger)
    XCTAssertEqual(restored[0].alarms, [alarm])
  }

  func testReminderWithNothingSensitivePassesThrough() async throws {
    let encryptor = makeEncryptor()
    let reminder = makeReminder(notes: nil, url: nil)
    let encrypted = try await encryptor.encryptReminders([reminder])
    XCTAssertNil(encrypted[0].notes)
  }

  // MARK: - Calendar Events

  func testEventEncryptSealsSensitiveFieldsAndDecryptsBack() async throws {
    let encryptor = makeEncryptor()
    let event = makeEvent(notes: "agenda", location: "Room 4")

    let encrypted = try await encryptor.encryptEvents([event])
    XCTAssertNotEqual(encrypted[0].notes, event.notes)
    XCTAssertNil(encrypted[0].location)
    XCTAssertNotNil(EncryptedCarrier.fromJSON(encrypted[0].notes ?? ""))
    XCTAssertEqual(encrypted[0].title, "Standup")

    let decrypted = try await encryptor.decryptEvents(encrypted)
    XCTAssertEqual(decrypted[0].notes, "agenda")
    XCTAssertEqual(decrypted[0].location, "Room 4")
  }

  // MARK: - Pull response

  func testDecryptResponseLeavesTombstonesUntouched() async throws {
    let encryptor = makeEncryptor()
    let tombstone = PullItem(
      id: "r1", data: makeReminder(notes: nil, url: nil), deleted: true,
      updatedAt: "2026-01-01", lastModified: "2026-01-01")
    let response = PullResponse(items: [tombstone], cursor: "1|r1", hasMore: false)

    let decrypted = try await encryptor.decryptResponse(response)
    XCTAssertEqual(decrypted.items.count, 1)
    XCTAssertTrue(decrypted.items[0].deleted)
  }

  func testPlaintextNotesSurviveDecrypt() async throws {
    let encryptor = makeEncryptor()
    let reminder = makeReminder(notes: "just text", url: nil)
    let decrypted = try await encryptor.decryptReminders([reminder])
    XCTAssertEqual(decrypted[0].notes, "just text")
  }
}
