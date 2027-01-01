import ActivityKit

struct StreamAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let count: Int
        let reconnecting: Int

        var total: Int { count + reconnecting }
        var summary: String {
            if total == 0 { return "Preview" }
            if reconnecting == 0 { return "\(count) live" }
            if count == 0 { return reconnecting == 1 ? "Reconnecting…" : "\(reconnecting) reconnecting" }
            return "\(count) live · \(reconnecting) reconnecting"
        }
    }
}
