import Foundation

public struct RGBA: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }

    /// Parse "#rrggbb". Invalid input falls back to opaque black.
    public static func hex(_ s: String) -> RGBA {
        var hex = s
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else {
            return RGBA(red: 0, green: 0, blue: 0)
        }
        return RGBA(
            red: Double((value >> 16) & 0xff) / 255.0,
            green: Double((value >> 8) & 0xff) / 255.0,
            blue: Double(value & 0xff) / 255.0
        )
    }

    public func dimmed(_ factor: Double = 0.4) -> RGBA {
        RGBA(red: red, green: green, blue: blue, alpha: alpha * factor)
    }
}

public struct Config: Codable, Equatable, Sendable {
    public var workingColor: RGBA
    public var needsInputColor: RGBA
    public var dormantUnseenColor: RGBA
    public var dormantSeenColor: RGBA
    public var staleAfterSeconds: Double
    public var maxDots: Int
    public var staleSessionTTLSeconds: Double

    public static let defaults = Config(
        workingColor: RGBA.hex("#3b82f6"),
        needsInputColor: RGBA.hex("#e0b956"),
        dormantUnseenColor: RGBA.hex("#58c142"),
        dormantSeenColor: RGBA.hex("#8a8a8a"),
        staleAfterSeconds: 600,
        maxDots: 8,
        staleSessionTTLSeconds: 86_400
    )

    /// Loads config.json. Missing file or any decode error → full defaults
    /// (a partial/invalid file is NOT merged — documented limitation, YAGNI for v1).
    public static func load(from url: URL) -> Config {
        guard let data = try? Data(contentsOf: url),
              let cfg = try? StateFile.decoder().decode(Config.self, from: data) else {
            return .defaults
        }
        return cfg
    }
}
