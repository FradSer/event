#if canImport(EventKit)

  import EventKit
  import EventModels
  import Foundation

  // MARK: - Reminder Service

  actor ReminderService {
    private let eventStore = EKEventStore()
    private let permissionService = PermissionService()

    /// Fetch reminders with optional filters
    func fetchReminders(
      listName: String? = nil,
      showCompleted: Bool = false,
      startDate: String? = nil,
      endDate: String? = nil
    ) async throws -> [Reminder] {
      try await permissionService.ensureRemindersAccess()

      let calendars: [EKCalendar]
      if let listName = listName {
        calendars = eventStore.calendars(for: .reminder).filter { $0.title == listName }
        if calendars.isEmpty {
          throw EventCLIError.notFound("List '\(listName)' not found")
        }
      } else {
        calendars = eventStore.calendars(for: .reminder)
      }

      // Parse the window bounds once before the fetch so a large store isn't
      // re-parsing two constant strings per item, and so an unparseable bound
      // throws (rather than silently returning the whole store) — but outside
      // the non-throwing EventKit completion closure.
      let parsedWindow = try DateValidator.validatedDateWindow(
        startDate: startDate,
        endDate: endDate
      )

      let predicate = eventStore.predicateForReminders(in: calendars)

      return try await withCheckedThrowingContinuation { continuation in
        eventStore.fetchReminders(matching: predicate) { ekReminders in
          guard let ekReminders = ekReminders else {
            continuation.resume(throwing: EventCLIError.eventKitError("Failed to fetch reminders"))
            return
          }

          var reminders = ekReminders.map { Reminder(from: $0) }

          // Filter by completion status
          if !showCompleted {
            reminders = reminders.filter { !$0.isCompleted }
          }

          // Filter by due-date window (startDate inclusive, endDate exclusive).
          if let parsedWindow {
            reminders = reminders.filter {
              DateValidator.isWithinDateWindow(
                $0.dueDate, start: parsedWindow.start, end: parsedWindow.end)
            }
          }

          continuation.resume(returning: reminders)
        }
      }
    }

    /// Create a new reminder
    func createReminder(
      title: String,
      listName: String? = nil,
      notes: String? = nil,
      url: String? = nil,
      dueDate: String? = nil,
      priority: Int? = nil,
      tags: String? = nil,
      parentTitle: String? = nil,
      flagged: Bool? = nil,
      locationTrigger: LocationTrigger? = nil,
      recurrenceRule: RecurrenceRule? = nil,
      alarmMinutes: [Int]? = nil,
      useShortcuts: Bool = true
    ) async throws -> Reminder {
      try await permissionService.ensureRemindersAccess()

      // Step 1: Create basic reminder via EventKit
      let reminderId = try createViaEventKit(
        title: title,
        listName: listName,
        notes: notes,
        url: url,
        dueDate: dueDate,
        priority: priority,
        locationTrigger: locationTrigger,
        recurrenceRule: recurrenceRule,
        alarmMinutes: alarmMinutes
      )

      // Step 2: Post-process with advanced features if needed (tags, flagged, parentTitle, url)
      if needsAdvancedProcessing(tags: tags, parentTitle: parentTitle, flagged: flagged, url: url) {
        try await postProcessReminder(
          id: reminderId,
          tags: tags,
          parentTitle: parentTitle,
          flagged: flagged,
          url: url,
          useShortcuts: useShortcuts
        )
      }

      // Step 3: Fetch and return final state
      return try fetchReminder(id: reminderId)
    }

    /// Update an existing reminder
    func updateReminder(
      id: String,
      title: String? = nil,
      completed: Bool? = nil,
      notes: String? = nil,
      dueDate: String? = nil,
      clearDue: Bool = false,
      startDate: String? = nil,
      clearStart: Bool = false,
      priority: Int? = nil,
      tags: String? = nil,
      url: String? = nil,
      parentTitle: String? = nil,
      flagged: Bool? = nil,
      locationTrigger: LocationTrigger? = nil,
      clearLocation: Bool = false,
      recurrenceRule: RecurrenceRule? = nil,
      clearRecurrence: Bool = false,
      alarmMinutes: [Int]? = nil,
      addAlarmMinutes: [Int]? = nil,
      useShortcuts: Bool = true
    ) async throws -> Reminder {
      try await permissionService.ensureRemindersAccess()

      // Step 1: Update basic properties via EventKit
      try updateViaEventKit(
        id: id,
        title: title,
        completed: completed,
        notes: notes,
        dueDate: dueDate,
        clearDue: clearDue,
        startDate: startDate,
        clearStart: clearStart,
        priority: priority,
        url: url,
        locationTrigger: locationTrigger,
        clearLocation: clearLocation,
        recurrenceRule: recurrenceRule,
        clearRecurrence: clearRecurrence,
        alarmMinutes: alarmMinutes,
        addAlarmMinutes: addAlarmMinutes
      )

      // Step 2: Post-process with advanced features if needed
      if needsAdvancedProcessing(tags: tags, parentTitle: parentTitle, flagged: flagged, url: url) {
        try await postProcessReminder(
          id: id,
          tags: tags,
          parentTitle: parentTitle,
          flagged: flagged,
          url: url,
          useShortcuts: useShortcuts
        )
      }

      // Step 3: Fetch and return final state
      return try fetchReminder(id: id)
    }

    /// Search reminders by keyword in title and notes
    func searchReminders(
      keyword: String,
      listName: String? = nil,
      showCompleted: Bool = false
    ) async throws -> [Reminder] {
      let reminders = try await fetchReminders(listName: listName, showCompleted: showCompleted)
      let lowercased = keyword.lowercased()
      return reminders.filter { reminder in
        reminder.title.lowercased().contains(lowercased)
          || (reminder.notes?.lowercased().contains(lowercased) ?? false)
      }
    }

    /// Delete a reminder
    func deleteReminder(id: String) async throws {
      try await permissionService.ensureRemindersAccess()

      guard let ekReminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
        throw EventCLIError.notFound("Reminder with ID '\(id)' not found")
      }

      try eventStore.remove(ekReminder, commit: true)
    }

    // MARK: - Helper Functions

    /// Check if advanced processing is needed
    private func needsAdvancedProcessing(
      tags: String?, parentTitle: String?, flagged: Bool?, url: String?
    ) -> Bool {
      return tags != nil || parentTitle != nil || flagged != nil || url != nil
    }

    /// Fetch a reminder by ID
    fileprivate func fetchReminder(id: String) throws -> Reminder {
      guard let ekReminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
        throw EventCLIError.notFound("Reminder with ID '\(id)' not found")
      }
      return Reminder(from: ekReminder)
    }

    /// Post-process reminder with advanced features via Shortcut
    private func postProcessReminder(
      id: String,
      tags: String?,
      parentTitle: String?,
      flagged: Bool?,
      url: String?,
      useShortcuts: Bool
    ) async throws {
      // Get reminder details for shortcut
      guard let ekReminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
        throw EventCLIError.notFound("Reminder with ID '\(id)' not found")
      }

      let title = ekReminder.title ?? ""
      let listName = ekReminder.calendar?.title ?? "Reminders"

      // If shortcuts are disabled, skip entirely
      if !useShortcuts {
        if tags != nil || parentTitle != nil || flagged != nil || url != nil {
          // Write the note to stderr. Stdout carries the JSON document the
          // caller parses, so a note printed there made every URL write look
          // like a parse failure even though the reminder was saved.
          DiagnosticNote.write(
            "Note: Advanced fields (tags, flagged, parentTitle, url) require Shortcut integration.\n"
              + "Use without --no-shortcuts to enable.\n"
          )
        }
        // Fallback for URL if shortcuts are disabled
        if let url = url, let validURL = URL(string: url) {
          ekReminder.url = validURL
          try eventStore.save(ekReminder, commit: true)
        }
        return
      }

      let shortcutsService = ShortcutsService()
      let shortcutName = "AdvancedReminderEdit"

      // Check if shortcut is installed
      let isShortcutInstalled: Bool
      do {
        isShortcutInstalled = try await shortcutsService.isShortcutInstalled(name: shortcutName)
      } catch {
        DiagnosticNote.write("Note: Could not check for shortcut. Advanced features disabled.\n")
        // Fallback for URL
        if let url = url, let validURL = URL(string: url) {
          ekReminder.url = validURL
          try eventStore.save(ekReminder, commit: true)
        }
        return
      }

      // Convert flagged to "Yes"/"No" string for shortcut
      let flaggedString: String? = flagged == true ? "Yes" : (flagged == false ? "No" : nil)

      if isShortcutInstalled {
        let payload = AdvancedReminderEditPayload(
          title: title,
          list: listName,
          tags: tags,
          url: url,
          parentTitle: parentTitle,
          isFlagged: flaggedString
        )

        do {
          _ = try await shortcutsService.runShortcut(name: shortcutName, input: payload)
          return
        } catch {
          DiagnosticNote.write("Note: Shortcut execution failed. Advanced features not set.\n")
          // Fallback for URL
          if let url = url, let validURL = URL(string: url) {
            ekReminder.url = validURL
            try eventStore.save(ekReminder, commit: true)
          }
          return
        }
      }

      // Shortcut not available - show info message
      DiagnosticNote.write(
        "Note: AdvancedReminderEdit shortcut not found.\n"
          + "Install it at: https://www.icloud.com/shortcuts/b578334075754da9ba6e50b501515808\n"
          + "Without it, only basic reminder fields (title, notes, dueDate, priority) can be set.\n"
      )
      // Fallback for URL
      if let url = url, let validURL = URL(string: url) {
        ekReminder.url = validURL
        try eventStore.save(ekReminder, commit: true)
      }
    }

    /// Build the DateComponents for a reminder due/start date.
    ///
    /// A date-only string ("yyyy-MM-dd") produces components without hour and minute,
    /// which is how EventKit represents an all-day reminder. Reminders.app then shows
    /// the day without a time. Anything else keeps the time component.
    static func reminderDateComponents(from dateString: String) throws -> DateComponents {
      if Date.isAllDayFormat(dateString) {
        let date = try Date.validated(dateString: dateString)
        return DateComponentsBuilder.buildAllDay(from: date, timeZone: .current)
      }

      let date = try Date.validated(dateTimeString: dateString)
      return DateComponentsBuilder.build(from: date, timeZone: .current)
    }

    /// Create reminder via EventKit (basic properties only)
    private func createViaEventKit(
      title: String,
      listName: String?,
      notes: String?,
      url: String?,
      dueDate: String?,
      priority: Int?,
      locationTrigger: LocationTrigger?,
      recurrenceRule: RecurrenceRule?,
      alarmMinutes: [Int]?
    ) throws -> String {
      let ekReminder = EKReminder(eventStore: eventStore)
      ekReminder.title = title

      // Set calendar (list)
      if let listName = listName {
        let calendars = eventStore.calendars(for: .reminder).filter { $0.title == listName }
        guard let calendar = calendars.first else {
          throw EventCLIError.notFound("List '\(listName)' not found")
        }
        ekReminder.calendar = calendar
      } else {
        ekReminder.calendar = eventStore.defaultCalendarForNewReminders()
      }

      // Set notes (basic notes, no tags/subtasks)
      if let notes = notes, !notes.isEmpty {
        ekReminder.notes = notes
      }

      // We no longer set URL here since it's handled by Shortcuts for better compatibility
      // The fallback is handled in postProcessReminder if shortcuts are disabled
      // Let EventKit create the item first, URL will be added later

      // Set due date
      if let dueDateString = dueDate {
        ekReminder.dueDateComponents = try Self.reminderDateComponents(from: dueDateString)
      }

      // Set priority
      if let priority = priority {
        ekReminder.priority = priority
      }

      // Set location-based alarm
      if let trigger = locationTrigger {
        ekReminder.addAlarm(trigger.toEKAlarm())
      }

      // Repeat rule (needs the due date set above)
      if let rule = recurrenceRule {
        try ekReminder.setRecurrenceRule(rule)
      }

      // Time-based alarms (need the due date set above)
      if let alarmMinutes {
        try ekReminder.setTimeAlarms(minutesBeforeDue: alarmMinutes)
      }

      try eventStore.save(ekReminder, commit: true)
      return ekReminder.calendarItemIdentifier
    }

    /// Update reminder via EventKit (basic properties only)
    private func updateViaEventKit(
      id: String,
      title: String?,
      completed: Bool?,
      notes: String?,
      dueDate: String?,
      clearDue: Bool,
      startDate: String?,
      clearStart: Bool,
      priority: Int?,
      url: String?,
      locationTrigger: LocationTrigger?,
      clearLocation: Bool,
      recurrenceRule: RecurrenceRule?,
      clearRecurrence: Bool,
      alarmMinutes: [Int]?,
      addAlarmMinutes: [Int]?
    ) throws {
      guard let ekReminder = eventStore.calendarItem(withIdentifier: id) as? EKReminder else {
        throw EventCLIError.notFound("Reminder with ID '\(id)' not found")
      }

      if let title = title {
        ekReminder.title = title
      }

      if let completed = completed {
        ekReminder.isCompleted = completed
      }

      if let notes = notes {
        ekReminder.notes = notes
      }

      // We no longer set URL here since it's handled by Shortcuts for better compatibility
      // The fallback is handled in postProcessReminder if shortcuts are disabled
      // Let EventKit create the item first, URL will be added later

      if clearDue {
        ekReminder.dueDateComponents = nil
      } else if let dueDateString = dueDate {
        ekReminder.dueDateComponents = try Self.reminderDateComponents(from: dueDateString)
      }

      if clearStart {
        ekReminder.startDateComponents = nil
      } else if let startDateString = startDate {
        ekReminder.startDateComponents = try Self.reminderDateComponents(from: startDateString)
      }

      if let priority = priority {
        ekReminder.priority = priority
      }

      // Location-based alarms: clear or replace. Either operation only touches the
      // location-based alarms; existing time-based alarms are preserved.
      if clearLocation || locationTrigger != nil {
        ekReminder.removeLocationAlarms()
      }
      if let trigger = locationTrigger {
        ekReminder.addAlarm(trigger.toEKAlarm())
      }

      // Repeat rule: clear or replace. After the due-date change, so --due and --recurrence
      // can be given together.
      if clearRecurrence {
        ekReminder.recurrenceRules = nil
      } else if let rule = recurrenceRule {
        try ekReminder.setRecurrenceRule(rule)
      }

      // Time-based alarms: replace ([] clears) or append. After the due-date change, so
      // --due and --alarm can be given together. Location alarms are preserved.
      if let alarmMinutes {
        try ekReminder.setTimeAlarms(minutesBeforeDue: alarmMinutes)
      }
      if let addAlarmMinutes {
        try ekReminder.addTimeAlarms(minutesBeforeDue: addAlarmMinutes)
      }

      try eventStore.save(ekReminder, commit: true)
    }
  }

  // MARK: - RemindersBackend Conformance

  extension ReminderService: RemindersBackend {
    func fetchReminder(byId id: String) async throws -> Reminder {
      try await permissionService.ensureRemindersAccess()
      return try fetchReminder(id: id)
    }

    func createReminder(_ params: CreateReminderParams) async throws -> Reminder {
      try await createReminder(
        title: params.title,
        listName: params.listName,
        notes: params.notes,
        url: params.url,
        dueDate: params.dueDate,
        priority: params.priority
      )
    }

    func updateReminder(id: String, params: UpdateReminderParams) async throws -> Reminder {
      try await updateReminder(
        id: id,
        title: params.title,
        completed: params.completed,
        notes: params.notes,
        dueDate: params.dueDate,
        clearDue: params.clearDue,
        startDate: params.startDate,
        clearStart: params.clearStart,
        priority: params.priority,
        url: params.url
      )
    }
  }

#endif
