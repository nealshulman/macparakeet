import XCTest
@testable import MacParakeetCore
@testable import MacParakeetViewModels

final class DictationRecoveryTests: XCTestCase {
    func testExpiryAndLaunchRecovery() throws {
        let files = FileManager.default
        // Directory enumeration resolves the /var alias to /private/var.
        let folder = files.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let manager = try DatabaseManager()
        let repo = DictationRepository(dbQueue: manager.dbQueue)
        let maintenance = DictationRecovery(repo: repo, folder: folder)
        // An exact second round-trips through SQLite at the 24-hour boundary.
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for state: Dictation.DictationStatus in [.completed, .cancelled, .error] {
            let url = folder.appendingPathComponent(UUID().uuidString + ".wav")
            try Data("old".utf8).write(to: url)
            let expired = Dictation(
                createdAt: now.addingTimeInterval(-86400), durationMs: 1000, rawTranscript: "expired",
                audioPath: url.path, status: state, updatedAt: now
            )
            try repo.save(expired)
        }
        let recent = Dictation(createdAt: now.addingTimeInterval(-86399), durationMs: 2000, rawTranscript: "current")
        try repo.save(recent)
        let interrupted = folder.appendingPathComponent("live-\(UUID().uuidString).wav")
        let failed = folder.appendingPathComponent("retry-\(UUID().uuidString).wav")
        for url in [interrupted, failed] {
            try Data("damaged".utf8).write(to: url)
            try files.setAttributes([.modificationDate: now], ofItemAtPath: url.path)
        }
        let first = try maintenance.sweep(now: now)
        XCTAssertTrue(first.changed)
        XCTAssertEqual(
            first.failures.compactMap(\.audioPath).map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path },
            [failed.resolvingSymlinksInPath().path]
        )
        XCTAssertEqual(try files.contentsOfDirectory(atPath: folder.path).count, 2)
        XCTAssertNotNil(try repo.fetch(id: recent.id))
        XCTAssertEqual(try maintenance.sweep(now: now, atLaunch: true).failures.count, 2)
        XCTAssertFalse(try maintenance.sweep(now: now, atLaunch: true).changed)
        XCTAssertEqual(try repo.fetchAll(limit: nil).count, 3)
        _ = try maintenance.sweep(now: now.addingTimeInterval(86402))
        XCTAssertTrue(try repo.fetchAll(limit: nil).isEmpty)
        XCTAssertTrue(try files.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @MainActor
    func testAutomaticRetryOnlyRunsOnceAndDoesNotDependOnHistorySearch() async throws {
        let repo = MockDictationRepository()
        let viewModel = DictationHistoryViewModel()
        let failure = Dictation(
            durationMs: 8000, rawTranscript: "", audioPath: "test.wav", status: .error
        )
        try repo.save(failure)
        viewModel.configure(dictationRepo: repo, retryFailedDictation: { id in
            var value = try XCTUnwrap(repo.fetch(id: id))
            value.status = .completed
            value.rawTranscript = "Recovered"
            try repo.save(value)
        })
        let now = failure.updatedAt
        viewModel.retryNext([failure], now: now)
        XCTAssertTrue(viewModel.retryingDictationIDs.isEmpty)
        viewModel.retryNext([failure], now: now.addingTimeInterval(6))
        viewModel.retryNext([failure], now: now.addingTimeInterval(7))
        XCTAssertEqual(viewModel.retryingDictationIDs, [failure.id])
        for _ in 0..<100 where !viewModel.retryingDictationIDs.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(repo.savedDictations.count, 2)
        XCTAssertEqual(try repo.fetch(id: failure.id)?.rawTranscript, "Recovered")
        XCTAssertEqual(DictationRecovery.retryDelay(after: 100), 300)
    }
}
