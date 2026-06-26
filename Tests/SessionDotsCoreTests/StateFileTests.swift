import Testing
import Foundation
@testable import SessionDotsCore

@Suite struct StateFileTests {
    private func tempDir() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func sample() -> SessionRecord {
        // whole-second dates so ISO8601 round-trips exactly
        SessionRecord(
            sessionId: "abc-123",
            base: .working,
            dormantKind: nil,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            startedAt: Date(timeIntervalSince1970: 1_699_999_000),
            cwd: "/Users/me/proj",
            tty: "/dev/ttys003",
            termProgram: "WarpTerminal",
            itermSessionId: nil
        )
    }

    @Test func testWriteThenReadRoundTrips() throws {
        let url = tempDir().appendingPathComponent("s.json")
        let rec = sample()
        try StateFile.write(rec, to: url)
        let back = try StateFile.read(url)
        #expect(rec == back)
    }

    @Test func testWriteOverwritesExisting() throws {
        let url = tempDir().appendingPathComponent("s.json")
        try StateFile.write(sample(), to: url)
        var updated = sample()
        updated.base = .dormant
        updated.dormantKind = .stopped
        try StateFile.write(updated, to: url)
        #expect(try StateFile.read(url).base == .dormant)
        #expect(try StateFile.read(url).dormantKind == .stopped)
    }

    @Test func testWriteCreatesMissingDirectory() throws {
        let url = tempDir().appendingPathComponent("nested/dir/s.json")
        try StateFile.write(sample(), to: url)
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func testDeleteRemovesFile() throws {
        let url = tempDir().appendingPathComponent("s.json")
        try StateFile.write(sample(), to: url)
        StateFile.delete(url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
