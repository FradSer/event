#if canImport(EventKit)

  import EventKit
  import EventModels

  // MARK: - Reminder Time Alarms

  /// Time-based alarms as minutes before the due date. They are stored as relative
  /// offsets, which follow later due-date changes. Alarms with a structured location
  /// are never touched.
  extension EKReminder {
    /// Replace every time-based alarm. An empty list clears them.
    func setTimeAlarms(minutesBeforeDue: [Int]) throws {
      try requireTimedDueDate(for: minutesBeforeDue)
      removeTimeAlarms()
      try addTimeAlarms(minutesBeforeDue: minutesBeforeDue)
    }

    /// Append alarms, skipping any offset the reminder already has or that repeats
    /// within this batch.
    func addTimeAlarms(minutesBeforeDue: [Int]) throws {
      try requireTimedDueDate(for: minutesBeforeDue)
      // Absolute alarms report a relativeOffset of 0 but do not follow the due date,
      // so they do not count as duplicates.
      var offsets = Set(
        (alarms ?? [])
          .filter { $0.structuredLocation == nil && $0.absoluteDate == nil }
          .map { $0.relativeOffset })
      for minutes in minutesBeforeDue {
        // Convert to Double before multiplying to avoid Int overflow traps.
        let offset = -Double(minutes) * 60.0
        if offsets.insert(offset).inserted {
          addAlarm(EKAlarm(relativeOffset: offset))
        }
      }
    }

    /// Remove every alarm that has no structured location.
    ///
    /// Snapshots the alarms first so the underlying array is not mutated during iteration.
    func removeTimeAlarms() {
      let timeAlarms = alarms?.filter { $0.structuredLocation == nil } ?? []
      for alarm in timeAlarms {
        removeAlarm(alarm)
      }
    }

    /// A relative alarm only has something to fire against when the due date has a time.
    private func requireTimedDueDate(for minutes: [Int]) throws {
      guard minutes.isEmpty || dueDateComponents?.hour != nil else {
        throw EventCLIError.invalidInput(
          "An alarm needs a due date with a time; set --due \"yyyy-MM-dd HH:mm:ss\".")
      }
    }
  }

#endif
