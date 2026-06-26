import Testing
import Foundation
@testable import SessionDotsCore

@Suite struct ConfigTests {
    @Test func testHexParsing() {
        let c = RGBA.hex("#3b82f6")
        #expect(abs(c.red - 0x3b / 255.0) < 0.001)
        #expect(abs(c.green - 0x82 / 255.0) < 0.001)
        #expect(abs(c.blue - 0xf6 / 255.0) < 0.001)
        #expect(abs(c.alpha - 1.0) < 0.001)
    }

    @Test func testDimmedReducesAlpha() {
        #expect(abs(RGBA.hex("#ffffff").dimmed(0.4).alpha - 0.4) < 0.001)
    }

    @Test func testDefaults() {
        let d = Config.defaults
        #expect(d.maxDots == 8)
        #expect(d.staleAfterSeconds == 600)
        #expect(d.staleSessionTTLSeconds == 86_400)
        #expect(d.needsInputColor == RGBA.hex("#e0b956"))
    }

    @Test func testLoadMissingFileReturnsDefaults() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID()).json")
        #expect(Config.load(from: url) == Config.defaults)
    }

    @Test func testLoadValidFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        var cfg = Config.defaults
        cfg.maxDots = 3
        try StateFile.encoder().encode(cfg).write(to: url)
        #expect(Config.load(from: url).maxDots == 3)
    }
}
