import SwiftUI

enum Tier: String, CaseIterable, Identifiable {
    case LOW, MED, HIGH, ALERT, ESCALATION

    var id: String { rawValue }

    var rank: Int {
        switch self {
        case .LOW: return 1
        case .MED: return 2
        case .HIGH: return 3
        case .ALERT: return 4
        case .ESCALATION: return 5
        }
    }

    var color: Color {
        switch self {
        case .LOW: return Palette.textMuted
        case .MED: return Palette.info
        case .HIGH: return Palette.caution
        case .ALERT, .ESCALATION: return Palette.negative
        }
    }

    var title: String {
        switch self {
        case .LOW: return "Low"
        case .MED: return "Medium"
        case .HIGH: return "High"
        case .ALERT: return "Alert"
        case .ESCALATION: return "Escalation"
        }
    }

    /// Tiers offered as the notification threshold.
    static let thresholds: [Tier] = [.MED, .HIGH, .ALERT]
}

struct AlertEvent: Identifiable, Equatable {
    let id = UUID()
    let tier: Tier
    let label: String
    let source: String
    let detail: String
    let date: Date
}

/// Wire format from watch_kali.py (compact JSON, one per BLE notification).
/// t = tier or "HB" (heartbeat); l = label; s = source; x = detail;
/// w / b = WiFi / BLE scanner status (heartbeat only); n = detection count.
struct WireMessage: Decodable {
    let t: String
    let l: String?
    let s: String?
    let x: String?
    let w: String?
    let b: String?
    let n: Int?
}
