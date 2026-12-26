#if canImport(EventKit)

  import EventModels
  import Foundation
  import XCTest

  @testable import event

  final class ReminderListMoverTests: XCTestCase {
    private let rejection = NSError(domain: "com.apple.reminderkit", code: -3002)
    private let created = Date(timeIntervalSince1970: 1_800_000_000.25)

    // MARK: - isCrossListRejection

    func testCrossListRejectionMatchesReminderKitCode() {
      XCTAssertTrue(ReminderListMover.isCrossListRejection(rejection))
    }

    func testCrossListRejectionMatchesNestedUnderlyingError() {
      let middle = NSError(
        domain: "middle", code: 1, userInfo: [NSUnderlyingErrorKey: rejection])
      let outer = NSError(
        domain: "EKErrorDomain", code: 29, userInfo: [NSUnderlyingErrorKey: middle])

      XCTAssertTrue(ReminderListMover.isCrossListRejection(outer))
    }

    func testCrossListRejectionIgnoresOtherErrors() {
      let others: [Error] = [
        NSError(domain: "com.apple.reminderkit", code: -3000),
        NSError(domain: "EKErrorDomain", code: -3002),
        NSError(
          domain: "EKErrorDomain", code: 1,
          userInfo: [NSUnderlyingErrorKey: NSError(domain: "other", code: -3002)]),
        EventCLIError.eventKitError("boom"),
      ]

      for error in others {
        XCTAssertFalse(ReminderListMover.isCrossListRejection(error), "\(error)")
      }
    }

    // MARK: - osascript

    func testOsascriptArgumentsPassIDsAsArgvOnly() {
      let arguments = ReminderListMover.osascriptArguments(
        reminderID: "REMINDER-\"quoted\"", listID: "LIST-ID")

      XCTAssertEqual(arguments.count, 4)
      XCTAssertEqual(arguments[0], "-e")
      XCTAssertTrue(arguments[1].contains("on run argv"))
      XCTAssertFalse(arguments[1].contains("REMINDER-"))
      XCTAssertFalse(arguments[1].contains("LIST-ID"))
      XCTAssertEqual(Array(arguments[2...]), ["REMINDER-\"quoted\"", "LIST-ID"])
    }

    // MARK: - movedReminderID

    private func candidate(_ id: String, _ title: String?, _ date: Date?)
      -> ReminderListMover.Candidate
    {
      ReminderListMover.Candidate(id: id, title: title, creationDate: date)
    }

    func testMovedReminderNeedsTitleAndCreationDate() {
      let candidates = [
        candidate("other-title", "Other", created),
        candidate("other-date", "Milk", created.addingTimeInterval(60)),
        candidate("match", "Milk", created),
      ]

      XCTAssertEqual(
        ReminderListMover.movedReminderID(
          in: candidates, title: "Milk", creationDate: created, excluding: []),
        "match")
    }

    func testMovedReminderReturnsNilWithoutMatch() {
      let candidates = [candidate("a", "Milk", created.addingTimeInterval(60))]

      XCTAssertNil(
        ReminderListMover.movedReminderID(
          in: candidates, title: "Milk", creationDate: created, excluding: []))
    }

    func testMovedReminderReturnsNilWhenAmbiguous() {
      let candidates = [candidate("a", "Milk", created), candidate("b", "Milk", created)]

      XCTAssertNil(
        ReminderListMover.movedReminderID(
          in: candidates, title: "Milk", creationDate: created, excluding: []))
    }

    func testMovedReminderReturnsNilWithoutCreationDate() {
      let candidates = [candidate("a", "Milk", nil)]

      XCTAssertNil(
        ReminderListMover.movedReminderID(
          in: candidates, title: "Milk", creationDate: nil, excluding: []))
    }

    func testMovedReminderToleratesSubsecondCreationDateDifference() {
      for offset in [0.4, -0.4] {
        let candidates = [candidate("a", "Milk", created.addingTimeInterval(offset))]

        XCTAssertEqual(
          ReminderListMover.movedReminderID(
            in: candidates, title: "Milk", creationDate: created, excluding: []),
          "a")
      }
    }

    func testMovedReminderRejectsCreationDateOutsideTolerance() {
      for offset in [1, 2, -2] as [TimeInterval] {
        let candidates = [candidate("a", "Milk", created.addingTimeInterval(offset))]

        XCTAssertNil(
          ReminderListMover.movedReminderID(
            in: candidates, title: "Milk", creationDate: created, excluding: []))
      }
    }

    func testMovedReminderReturnsNilForTwoCandidatesWithinTolerance() {
      let candidates = [
        candidate("a", "Milk", created),
        candidate("b", "Milk", created.addingTimeInterval(0.4)),
      ]

      XCTAssertNil(
        ReminderListMover.movedReminderID(
          in: candidates, title: "Milk", creationDate: created, excluding: []))
    }

    func testMovedReminderIgnoresReminderAlreadyInTargetList() {
      let candidates = [candidate("old", "Milk", created)]

      XCTAssertNil(
        ReminderListMover.movedReminderID(
          in: candidates, title: "Milk", creationDate: created, excluding: ["old"]))
    }

    func testMovedReminderPicksNewOneBesidePreexistingMatch() {
      let candidates = [
        candidate("old", "Milk", created),
        candidate("moved", "Milk", created.addingTimeInterval(0.4)),
      ]

      XCTAssertEqual(
        ReminderListMover.movedReminderID(
          in: candidates, title: "Milk", creationDate: created, excluding: ["old"]),
        "moved")
    }

    // MARK: - Errors after a move

    func testErrorAfterMoveNamesListAndFinalID() {
      let cause = EventCLIError.notFound("gone")

      let error = ReminderListMover.errorAfterMove(cause, movedTo: "Work", id: "NEW-ID")

      guard case EventCLIError.eventKitError(let message) = error else {
        return XCTFail("Unexpected error: \(error)")
      }
      XCTAssertEqual(
        message,
        ReminderListMover.movedButNotSavedMessage(
          listName: "Work", movedID: "NEW-ID", underlying: cause))
    }

    func testErrorWithoutMoveIsUnchanged() {
      let cause = NSError(domain: "other", code: 7)

      let error = ReminderListMover.errorAfterMove(cause, movedTo: nil, id: "ID")

      XCTAssertEqual(error as NSError, cause)
    }

    // MARK: - URL saved with the other edits

    func testDirectURLOnlyWhenShortcutsAreDisabled() {
      XCTAssertEqual(
        ReminderService.directURL("https://example.com", useShortcuts: false),
        URL(string: "https://example.com"))
      XCTAssertNil(ReminderService.directURL("https://example.com", useShortcuts: true))
    }

    func testDirectURLIgnoresMissingOrInvalidURL() {
      XCTAssertNil(ReminderService.directURL(nil, useShortcuts: false))
      XCTAssertNil(ReminderService.directURL("", useShortcuts: false))
    }

    // MARK: - listIDToMoveTo

    func testAmbiguousDestinationDoesNotMoveToAnArbitraryAccount() throws {
      XCTAssertThrowsError(
        try ReminderListMover.listIDToMoveTo(namedIDs: ["a", "b"], currentID: "c"))
      XCTAssertEqual(try ReminderListMover.listIDToMoveTo(namedIDs: ["a"], currentID: nil), "a")
    }

    func testListChoiceIsNoOpWhenAnyMatchIsCurrentList() throws {
      XCTAssertNil(try ReminderListMover.listIDToMoveTo(namedIDs: ["a", "b"], currentID: "b"))
      XCTAssertNil(try ReminderListMover.listIDToMoveTo(namedIDs: ["a"], currentID: "a"))
    }

    func testListChoiceIsNilWithoutMatches() throws {
      XCTAssertNil(try ReminderListMover.listIDToMoveTo(namedIDs: [], currentID: "a"))
    }

    // MARK: - After the move

    func testMovedButNotSavedMessageReportsMoveNewIDAndCause() {
      let message = ReminderListMover.movedButNotSavedMessage(
        listName: "Work", movedID: "NEW-ID",
        underlying: EventCLIError.invalidInput("bad rule"))

      XCTAssertEqual(
        message,
        "The reminder was moved to 'Work' (ID: NEW-ID), but the other changes were not saved: "
          + "Invalid input: bad rule. Do not repeat the move; retry the other changes with this ID."
      )
    }

    func testPauseCompletesWhenNotCancelled() async {
      let completed = await ReminderListMover.pause(for: .milliseconds(1))

      XCTAssertTrue(completed)
    }

    func testPauseReportsCancellationWithoutThrowing() async {
      let task = Task {
        await ReminderListMover.pause(for: .seconds(30))
      }
      task.cancel()
      let completed = await task.value

      XCTAssertFalse(completed)
    }

    // MARK: - Process runner (never osascript)

    private func runShell(_ script: String, timeout: TimeInterval = 10) throws {
      try ReminderListMover.run(
        executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", script], timeout: timeout)
    }

    private func failureMessage(_ script: String, timeout: TimeInterval = 10) -> String {
      var message = ""
      XCTAssertThrowsError(try runShell(script, timeout: timeout)) { error in
        guard case EventCLIError.eventKitError(let text) = error else {
          return XCTFail("Unexpected error: \(error)")
        }
        message = text
      }
      return message
    }

    func testRunSucceedsOnZeroExit() {
      XCTAssertNoThrow(try runShell("echo ignored; exit 0"))
    }

    func testRunReportsStderr() {
      let message = failureMessage("echo out; echo kaboom >&2; exit 1")

      XCTAssertTrue(message.contains("kaboom"), message)
      XCTAssertFalse(message.contains("out\n"), message)
      XCTAssertFalse(message.contains("Automation"), message)
    }

    func testRunMentionsAutomationPermission() {
      let message = failureMessage("echo 'Not authorized (-1743)' >&2; exit 1")

      XCTAssertTrue(message.contains("Automation"), message)
    }

    func testRunDrainsLargeStderr() {
      let message = failureMessage("head -c 1000000 /dev/zero | tr '\\0' x >&2; exit 1")

      XCTAssertGreaterThan(message.count, 999_999)
    }

    func testRunTerminatesOnTimeout() {
      let start = Date()
      let message = failureMessage("exec sleep 30", timeout: 0.5)

      XCTAssertTrue(message.contains("timed out"), message)
      XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testRunKillsChildThatIgnoresSIGTERM() {
      let start = Date()
      let message = failureMessage("trap '' TERM; exec sleep 8", timeout: 0.3)

      XCTAssertTrue(message.contains("timed out"), message)
      XCTAssertLessThan(Date().timeIntervalSince(start), 6)
    }

    func testRunDoesNotWaitForGrandchildHoldingStderr() {
      let start = Date()
      let message = failureMessage("sleep 8 & echo kaboom >&2; exit 1")

      XCTAssertTrue(message.contains("kaboom"), message)
      XCTAssertLessThan(Date().timeIntervalSince(start), 6)
    }

    func testAppleScriptTimeoutFitsInsideTheCallerLimit() {
      let lookup: TimeInterval = 5

      XCTAssertLessThan(
        ReminderListMover.appleScriptTimeout + ReminderListMover.killGrace + lookup, 30)
    }
  }

#endif
