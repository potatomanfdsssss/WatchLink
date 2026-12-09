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

    // Same colour logic as the terminal: LOW yellow, MED orange, HIGH red,
    // ALERT/ESCALATION solid red.
    var color: Color {
        switch self {
        case .LOW: return Palette.lowYellow
        case .MED: return Palette.caution
        case .HIGH, .ALERT, .ESCALATION: return Palette.negative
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
    static let thresholds: [Tier] = [.LOW, .MED, .HIGH, .ALERT]

    static func from(_ raw: String?) -> Tier {
        Tier(rawValue: raw ?? "") ?? .LOW
    }
}

/// One alert (a beep on the scanner).
struct AlertEvent: Identifiable, Equatable {
    let id = UUID()
    let tier: Tier
    let label: String
    let mac: String
    let source: String
    let detail: String
    let date: Date
}

/// One row of the scanner's "Confirmed Matches" table.
struct TableRow: Identifiable, Equatable {
    var id: String { mac }
    let mac: String
    var source: String = ""
    var tier: Tier = .LOW
    var label: String = ""
    var isBackground: Bool = false
    var time: String = ""
    var rate: String = "—"
    var detail: String = ""
}

/// Scanner status line (also the heartbeat).
struct ScannerStatus: Equatable {
    var ble: String = "—"
    var bleDevices: Int = 0
    var wifi: String = "—"
    var wifiPackets: Int = 0
    var wifiDevices: Int = 0
    var detections: Int = 0
}

/// Wire format from watch_kali.py. All fields optional; "t" says which apply.
struct WireMessage: Decodable {
    let t: String
    // status
    let b: String?
    let bn: Int?
    let w: String?
    let wp: Int?
    let wn: Int?
    let n: Int?
    // order
    let k: [String]?
    // row / alert
    let m: String?
    let s: String?
    let r: String?
    let l: String?
    let g: Int?
    let x: String?
    // fast columns: [[mac, time, rate, detail]]
    let p: [[String]]?
}
