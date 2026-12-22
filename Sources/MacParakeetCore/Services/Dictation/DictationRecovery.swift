import AVFoundation
import Foundation
import os

/// Keep unfinished microphone captures separate from files owned by History.
/// Only this app writes here. File imports, meetings and the upstream app use other paths.
public struct DictationRecovery: Sendable {
    public static let lifetime: TimeInterval = 24 * 60 * 60
    public static let directory = URL(fileURLWithPath: AppPaths.dictationsDir, isDirectory: true)
    private static let logger = Logger(subsystem: "com.macparakeet.dev", category: "Recovery")
    private let repo: DictationRepositoryProtocol
    private let folder: URL

    public init(repo: DictationRepositoryProtocol, folder: URL = Self.directory) {
        self.repo = repo
        self.folder = folder
    }

    static func captureURL() -> URL? {
        let preferences = UserDefaults.standard
        guard Bundle.main.bundleIdentifier == "com.macparakeet.dev",
            preferences.bool(forKey: "saveDictationHistory"), preferences.bool(forKey: "saveAudioRecordings")
        else { return nil }
        return directory.appendingPathComponent("live-\(UUID().uuidString).wav")
    }

    /// Error paths previously unlinked even a usable WAV. A rename makes it
    /// available to the next sweep without racing transcription of a live take.
    static func finishUnclaimed(_ url: URL) {
        guard url.lastPathComponent.hasPrefix("live-"),
            url.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path
        else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        let target = directory.appendingPathComponent("retry-" + String(url.lastPathComponent.dropFirst(5)))
        do {
            try FileManager.default.moveItem(at: url, to: target)
        } catch {
            logger.error("Unfinished audio will be checked at next launch")
        }
    }

    public struct Sweep: Sendable {
        public var changed = false
        public var failures: [Dictation] = []
    }

    /// Run at launch before the microphone is available, then periodically.
    /// Always expire against the original date, even after many retries.
    public func sweep(now: Date = Date(), atLaunch: Bool = false) throws -> Sweep {
        let files = FileManager.default
        let cutoff = now.addingTimeInterval(-Self.lifetime)
        var result = Sweep()
        let history = try repo.fetchAll(limit: nil)
        let known = Set(history.compactMap(\.audioPath))
        for take in history {
            if take.createdAt <= cutoff {
                if let path = take.audioPath, files.fileExists(atPath: path) {
                    let url = URL(fileURLWithPath: path)
                    if url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path {
                        do { try files.removeItem(at: url) }
                        catch {
                            Self.logger.error("Could not expire recording. Retrying on next sweep.")
                            continue
                        }
                    }
                }
                _ = try repo.delete(id: take.id)
                result.changed = true
            } else if take.status == .error, let path = take.audioPath, files.fileExists(atPath: path) {
                result.failures.append(take)
            }
        }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        for url in try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) {
            guard url.pathExtension == "wav", !known.contains(url.path) else { continue }
            let stem = url.deletingPathExtension().lastPathComponent
            let pending = stem.hasPrefix("retry-")
            guard pending || atLaunch else { continue }
            let name = pending ? String(stem.dropFirst(6)) : stem.hasPrefix("live-") ? String(stem.dropFirst(5)) : stem
            guard let id = UUID(uuidString: name), try repo.fetch(id: id) == nil,
                let info = try? url.resourceValues(forKeys: keys),
                info.isRegularFile == true, info.isSymbolicLink != true,
                let date = info.contentModificationDate else { continue }
            if date <= cutoff {
                try files.removeItem(at: url)
                continue
            }
            // Even an unreadable file stays available for download and retry.
            let audio = try? AVAudioFile(forReading: url)
            let duration = audio.map { Int(Double($0.length) * 1000 / $0.processingFormat.sampleRate) } ?? 0
            let take = Dictation(
                id: id, createdAt: date, durationMs: duration, rawTranscript: "", audioPath: url.path,
                processingMode: .clean, status: .error, errorMessage: "Recording saved. Waiting to transcribe.",
                updatedAt: date
            )
            try repo.save(take)
            result.changed = true
            result.failures.append(take)
        }
        return result
    }

    public static func retryDelay(after attempts: Int) -> TimeInterval {
        switch attempts {
        case ...0: 5
        case 1: 15
        case 2: 60
        default: 300
        }
    }
}
