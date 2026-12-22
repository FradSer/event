#if canImport(EventKit)

  import EventModels
  import Foundation

  /// Fallback for moving a reminder between lists when EventKit refuses to, as
  /// reported for macOS 26 and shared lists. AppleScript `move` still works there,
  /// but it may give the reminder a new ID.
  enum ReminderListMover {
    /// What identifies a moved reminder once its ID may have changed.
    struct Candidate {
      let id: String
      let title: String?
      let creationDate: Date?
    }

    private static let script = """
      on run argv
        tell application "Reminders"
          move (first reminder whose id is ("x-apple-reminder://" & item 1 of argv)) to (first list whose id is item 2 of argv)
        end tell
      end run
      """

    static func isCrossListRejection(_ error: Error) -> Bool {
      let error = error as NSError
      if error.domain == "com.apple.reminderkit", error.code == -3002 {
        return true
      }
      guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? Error else { return false }
      return isCrossListRejection(underlying)
    }

    /// The IDs are passed as argv so they are never parsed as script source.
    static func osascriptArguments(reminderID: String, listID: String) -> [String] {
      ["-e", script, reminderID, listID]
    }

    /// The only candidate with this title and a creation date less than a second away,
    /// or `nil` when there is none or more than one.
    static func movedReminderID(
      in candidates: [Candidate], title: String?, creationDate: Date?
    ) -> String? {
      guard let creationDate else { return nil }
      let matches = candidates.filter {
        guard $0.title == title, let date = $0.creationDate else { return false }
        return abs(date.timeIntervalSince(creationDate)) < 1
      }
      return matches.count == 1 ? matches[0].id : nil
    }

    /// The list to move to among those sharing the requested name: `nil` (no move) if
    /// the reminder is already in one of them, else the first.
    static func listIDToMoveTo(namedIDs: [String], currentID: String?) -> String? {
      if let currentID, namedIDs.contains(currentID) {
        return nil
      }
      return namedIDs.first
    }

    static func movedButNotSavedMessage(listName: String, movedID: String, underlying: Error)
      -> String
    {
      "The reminder was moved to '\(listName)' (ID: \(movedID)), but the other changes were not "
        + "saved: \(underlying.localizedDescription). Do not repeat the move; retry the other "
        + "changes with this ID."
    }

    /// Sleep, returning `false` instead of throwing when the task is cancelled.
    static func pause(for duration: Duration) async -> Bool {
      do {
        try await Task.sleep(for: duration)
        return true
      } catch {
        return false
      }
    }

    static func moveWithAppleScript(reminderID: String, listID: String) throws {
      try run(
        executable: URL(fileURLWithPath: "/usr/bin/osascript"),
        arguments: osascriptArguments(reminderID: reminderID, listID: listID),
        timeout: 60
      )
    }

    /// Run a process, discarding stdout and reporting stderr if it fails.
    static func run(executable: URL, arguments: [String], timeout: TimeInterval) throws {
      let process = Process()
      let errorPipe = Pipe()
      process.executableURL = executable
      process.arguments = arguments
      process.standardOutput = FileHandle.nullDevice
      process.standardError = errorPipe
      try process.run()

      let terminator = DispatchWorkItem { process.terminate() }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: terminator)
      // Drain stderr before waiting: a full pipe would block the child forever.
      let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      terminator.cancel()

      if process.terminationReason == .uncaughtSignal {
        throw EventCLIError.eventKitError(
          "AppleScript move timed out or was interrupted; check which list the reminder is in "
            + "before retrying."
        )
      }
      guard process.terminationStatus == 0 else {
        var message =
          "AppleScript move failed: "
          + String(decoding: errorData, as: UTF8.self)
          .trimmingCharacters(in: .whitespacesAndNewlines)
        if message.contains("-1743") {
          message +=
            "\nAllow access under System Settings > Privacy & Security > Automation > Reminders."
        }
        throw EventCLIError.eventKitError(message)
      }
    }
  }

#endif
