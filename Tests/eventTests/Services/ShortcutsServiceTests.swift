#if canImport(EventKit)
  import EventModels
  import Foundation
  import XCTest

  @testable import event

  final class ShortcutsServiceTests: XCTestCase {

    // Exercise the process and pipe handling without listing or launching user shortcuts.
    private func fixture() throws -> ShortcutsService {
      let file = FileManager.default.temporaryDirectory
        .appendingPathComponent("shortcuts-\(UUID().uuidString)")
      let script = """
        #!/bin/sh
        case "$1" in
          list) echo Fixture ;;
          run)
            input=$(cat)
            [ "$2" = Fixture ] || exit 1
            printf '%s' "$input"
            ;;
          *) exit 2 ;;
        esac
        """
      try Data(script.utf8).write(to: file, options: .withoutOverwriting)
      addTeardownBlock { try FileManager.default.removeItem(at: file) }
      try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
      return ShortcutsService(executableURL: file)
    }

    func testShortcutsServiceInitialization() async {
      let service = ShortcutsService()
      XCTAssertNotNil(service)
    }

    func testIsShortcutInstalledReturnsFalseForNonexistentShortcut() async throws {
      let service = try fixture()
      let isInstalled = try await service.isShortcutInstalled(name: "NonexistentShortcut_12345_XYZ")

      XCTAssertFalse(isInstalled)
    }

    func testMatchesShortcutAndPassesInputAsJSON() async throws {
      let service = try fixture()
      let found = try await service.isShortcutInstalled(name: "Fixture")
      XCTAssertTrue(found)
      let result = try await service.runShortcut(name: "Fixture", input: ["title": "Test"])
      let decoded = try JSONDecoder().decode([String: String].self, from: Data(result.utf8))
      XCTAssertEqual(decoded, ["title": "Test"])
    }

    func testRunShortcutThrowsForNonexistentShortcut() async throws {
      let service = try fixture()
      let payload = ShortcutReminderPayload(
        title: "Test",
        listName: nil,
        notes: nil,
        url: nil,
        tags: nil,
        parentTitle: nil
      )

      do {
        _ = try await service.runShortcut(name: "NonexistentShortcut_12345_XYZ", input: payload)
        XCTFail("Expected error to be thrown")
      } catch {
        XCTAssertTrue(error is EventCLIError)
      }
    }
  }
#endif
