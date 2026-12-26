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
    /// or `nil` when there is none or more than one. `excluding` holds the IDs that
    /// were in the target list before the move, which cannot be the moved reminder.
    static func movedReminderID(
      in candidates: [Candidate], title: String?, creationDate: Date?, excluding: Set<String>
    ) -> String? {
      guard let creationDate else { return nil }
      let matches = candidates.filter {
        guard !excluding.contains($0.id), $0.title == title, let date = $0.creationDate else {
          return false
        }
        return abs(date.timeIntervalSince(creationDate)) < 1
      }
      return matches.count == 1 ? matches[0].id : nil
    }

    /// A title may resolve to a personal list and a shared list. Never guess the
    /// destination. An edit naming the current list needs no move.
    static func listIDToMoveTo(namedIDs: [String], currentID: String?) throws -> String? {
      if let currentID, namedIDs.contains(currentID) {
        return nil
      }
      guard namedIDs.count <= 1 else {
        throw EventCLIError.invalidInput(
          "Multiple lists have this name. Give the destination a unique name before moving.")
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

    // The MCP server kills this CLI after 30 s: timeout, kill grace and re-read must fit.
    static let appleScriptTimeout: TimeInterval = 20
    static let killGrace: TimeInterval = 2

    /// Once the move has happened, replace a bare error with one that says so.
    static func errorAfterMove(_ error: Error, movedTo listName: String?, id: String) -> Error {
      guard let listName else { return error }
      return EventCLIError.eventKitError(
        movedButNotSavedMessage(listName: listName, movedID: id, underlying: error))
    }

    static func moveWithAppleScript(reminderID: String, listID: String) throws {
      try run(
        executable: URL(fileURLWithPath: "/usr/bin/osascript"),
        arguments: osascriptArguments(reminderID: reminderID, listID: listID),
        timeout: appleScriptTimeout
      )
    }

    /// Run a process, discarding stdout and reporting stderr if it fails.
    static func run(executable: URL, arguments: [String], timeout: TimeInterval) throws {
      // stderr goes to a file, not a pipe: a pipe can fill up and block the child, and
      // reading it would wait on any grandchild that outlives the child.
      let errorFile = FileManager.default.temporaryDirectory
        .appendingPathComponent("event-stderr-\(UUID().uuidString)")
      try Data().write(to: errorFile)
      defer { try? FileManager.default.removeItem(at: errorFile) }
      let errorHandle = try FileHandle(forWritingTo: errorFile)
      defer { try? errorHandle.close() }

      let process = Process()
      process.executableURL = executable
      process.arguments = arguments
      process.standardOutput = FileHandle.nullDevice
      process.standardError = errorHandle
      try process.run()

      let terminator = DispatchWorkItem { process.terminate() }
      let killer = DispatchWorkItem { _ = kill(process.processIdentifier, SIGKILL) }
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: terminator)
      DispatchQueue.global().asyncAfter(deadline: .now() + timeout + killGrace, execute: killer)
      process.waitUntilExit()
      terminator.cancel()
      killer.cancel()
      // Only used for the message: failing to read it must not hide a move that worked.
      let errorData = (try? Data(contentsOf: errorFile)) ?? Data()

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
