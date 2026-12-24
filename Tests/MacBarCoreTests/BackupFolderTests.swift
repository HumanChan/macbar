import Foundation
import Testing
@testable import MacBarCore

@Suite final class BackupFolderTests {
    private let url = FileManager.default.temporaryDirectory.appending(path: "macbar-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    deinit { try? FileManager.default.removeItem(at: url) }

    private func names() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: url.path).sorted() }

    @Test func savesWhatItIsGiven() throws {
        let saved = try BackupFolder(url).save(Data("one".utf8), as: "order", at: start)
        #expect(try Data(contentsOf: saved) == Data("one".utf8))
        #expect(saved.lastPathComponent.hasPrefix("order-") && saved.pathExtension == "plist")
    }

    @Test func keepsTheFirstAndTheLatest() throws {
        let folder = BackupFolder(url, limit: 3)
        for index in 0..<6 { _ = try folder.save(Data("\(index)".utf8), as: "order", at: start.addingTimeInterval(Double(index) * 60)) }
        let contents = try names().map { try String(contentsOf: url.appending(path: $0), encoding: .utf8) }
        #expect(contents == ["0", "4", "5"])
    }

    @Test func kindsDoNotPushEachOtherOut() throws {
        let folder = BackupFolder(url, limit: 2)
        _ = try folder.save(Data(), as: "switches", at: start)
        for index in 0..<4 { _ = try folder.save(Data(), as: "order", at: start.addingTimeInterval(Double(index) * 60)) }
        #expect(try names().filter { $0.hasPrefix("switches-") }.count == 1)
        #expect(try names().filter { $0.hasPrefix("order-") }.count == 2)
    }

    @Test func aBackupIsNeverOverwritten() throws {
        let folder = BackupFolder(url)
        _ = try folder.save(Data("one".utf8), as: "order", at: start)
        #expect(throws: (any Error).self) { try folder.save(Data("two".utf8), as: "order", at: start) }
    }

    @Test func saysWhenItCannotSave() throws {
        try Data().write(to: url)
        #expect(throws: (any Error).self) { try BackupFolder(url).save(Data(), as: "order", at: start) }
    }

    @MainActor @Test func oneCopyPerLaunch() throws {
        let backups = SessionBackups(BackupFolder(url))
        #expect(backups.ensure("order", of: Data("before".utf8)))
        #expect(backups.ensure("order", of: Data("after".utf8)))
        #expect(try names().count == 1)
        #expect(try String(contentsOf: url.appending(path: names()[0]), encoding: .utf8) == "before")
    }

    @MainActor @Test func aFailedCopyIsTriedAgain() throws {
        try Data().write(to: url)
        let backups = SessionBackups(BackupFolder(url))
        #expect(!backups.ensure("order", of: Data()))
        try FileManager.default.removeItem(at: url)
        #expect(backups.ensure("order", of: Data()))
    }
}
