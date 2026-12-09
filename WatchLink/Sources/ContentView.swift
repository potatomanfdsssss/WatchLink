import SwiftUI

struct ContentView: View {
    @EnvironmentObject var link: LinkManager

    var body: some View {
        TabView {
            LiveScreen()
                .tabItem { Label("Live", systemImage: "dot.radiowaves.left.and.right") }
            AlertsScreen()
                .tabItem { Label("Alerts", systemImage: "bell") }
                .badge(link.alerts.isEmpty ? 0 : min(link.alerts.count, 99))
            SettingsScreen()
                .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
        }
        .tint(Palette.accentBright)
    }
}

// MARK: - Shared page frame

struct Page<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title)
                        .font(Fonts.display(30, .bold))
                        .tracking(-0.6)
                        .foregroundColor(Palette.textPrimary)
                        .padding(.top, 8)
                    content()
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
        }
    }
}

// MARK: - Live (mirrors the terminal)

struct LiveScreen: View {
    @EnvironmentObject var link: LinkManager

    var body: some View {
        Page(title: "Live") {
            StatusPanel()
            HStack {
                Eyebrow(text: "Confirmed matches")
                Spacer()
                Text("\(link.rows.count)")
                    .font(Fonts.mono(13, .bold))
                    .foregroundColor(Palette.textMuted)
            }
            .padding(.top, 4)
            if link.rows.isEmpty {
                Text("No detections yet — waiting...")
                    .font(Fonts.body(15))
                    .foregroundColor(Palette.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
            } else {
                ForEach(link.rows) { row in
                    TableRowCard(row: row)
                }
            }
        }
    }
}

/// The terminal's header panel: link state plus the scanner status line.
/// Flashes in the alert's colour for a few seconds, like the terminal.
struct StatusPanel: View {
    @EnvironmentObject var link: LinkManager

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let flashing = context.date < link.flashUntil
            let flashColor = link.flashTier?.color ?? Palette.negative
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    if flashing {
                        Text("*** DETECTION ***")
                            .font(Fonts.mono(13, .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(flashColor))
                    } else {
                        Eyebrow(text: "Scanner")
                    }
                    Spacer()
                    Pill(text: stateText(now: context.date), color: stateColor(now: context.date))
                }
                statusLine("BLE", link.status.ble)
                statusLine("BLE devices in range", "\(link.status.bleDevices)")
                statusLine("WiFi", link.status.wifi)
                statusLine("WiFi packets seen", "\(link.status.wifiPackets)")
                statusLine("WiFi devices in range", "\(link.status.wifiDevices)")
                if link.linkState != .connected {
                    Button(action: link.reconnect) {
                        Text("Search again")
                            .font(Fonts.body(15, .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: Radius.md).fill(Palette.accent))
                    }
                }
            }
            .card(tint: flashing ? flashColor : nil)
        }
    }

    private func statusLine(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
                .font(Fonts.body(14, .medium))
                .foregroundColor(Palette.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(Fonts.mono(13, .regular))
                .foregroundColor(Palette.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func stateText(now: Date) -> String {
        switch link.linkState {
        case .connected:
            guard let heard = link.lastHeard else { return "Connected" }
            let s = max(0, Int(now.timeIntervalSince(heard)))
            return s <= 5 ? "Live" : "Quiet \(s)s"
        case .connecting: return "Reconnecting"
        case .searching: return "Searching"
        case .bluetoothOff: return "Bluetooth off"
        case .unauthorized: return "No permission"
        }
    }

    private func stateColor(now: Date) -> Color {
        switch link.linkState {
        case .connected:
            guard let heard = link.lastHeard else { return Palette.caution }
            return now.timeIntervalSince(heard) <= 5 ? Palette.positive : Palette.caution
        case .connecting, .searching: return Palette.caution
        case .bluetoothOff, .unauthorized: return Palette.negative
        }
    }
}

/// One row of "Confirmed Matches": every terminal column, stacked for a phone.
struct TableRowCard: View {
    let row: TableRow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TierTag(tier: row.tier, solid: row.tier == .ALERT || row.tier == .ESCALATION)
                Text(row.source)
                    .font(Fonts.mono(12, .bold))
                    .foregroundColor(sourceColor)
                Spacer()
                Text(row.time)
                    .font(Fonts.mono(12, .regular))
                    .foregroundColor(Palette.textMuted)
            }
            Text(row.label)
                .font(Fonts.body(15, .semibold))
                .foregroundColor(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            detailLine("MAC", row.mac)
            if !row.detail.isEmpty {
                detailLine("Detail", row.detail)
            }
            detailLine("Rate", row.rate)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Palette.surface))
        .overlay(
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .stroke(Palette.border, lineWidth: 1)
        )
        .opacity(row.isBackground ? 0.5 : 1) // background fixtures dimmed, like the terminal
    }

    private var sourceColor: Color {
        if row.source == "ESCALATION" { return Palette.negative }
        if row.source == "BLE" { return Color(hex: 0x4FC3E8) }
        return Palette.positive
    }

    private func detailLine(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name.uppercased())
                .font(Fonts.body(11, .bold))
                .tracking(1.2)
                .foregroundColor(Palette.textMuted)
                .frame(width: 52, alignment: .leading)
            Text(value)
                .font(Fonts.mono(12, .regular))
                .foregroundColor(Palette.textSecondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Tier label in the terminal's style: coloured text, or solid for ALERT.
struct TierTag: View {
    let tier: Tier
    var solid: Bool = false

    var body: some View {
        Text(tier.rawValue)
            .font(Fonts.mono(12, .bold))
            .foregroundColor(solid ? .white : tier.color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(solid ? tier.color : tier.color.opacity(0.16))
            )
    }
}

// MARK: - Alerts

struct AlertsScreen: View {
    @EnvironmentObject var link: LinkManager

    var body: some View {
        Page(title: "Alerts") {
            HStack {
                Eyebrow(text: "Every detection, newest first")
                Spacer()
                if !link.alerts.isEmpty {
                    Button("Clear", action: link.clearAlerts)
                        .font(Fonts.body(14, .semibold))
                        .foregroundColor(Palette.accentBright)
                }
            }
            if link.alerts.isEmpty {
                Text("No alerts yet.")
                    .font(Fonts.body(15))
                    .foregroundColor(Palette.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
            } else {
                ForEach(link.alerts) { event in
                    AlertCard(event: event)
                }
            }
        }
    }
}

struct AlertCard: View {
    let event: AlertEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TierTag(tier: event.tier, solid: event.tier == .ALERT || event.tier == .ESCALATION)
                Text(event.source)
                    .font(Fonts.mono(12, .bold))
                    .foregroundColor(Palette.textSecondary)
                Spacer()
                Text(event.date, format: .dateTime.hour().minute().second())
                    .font(Fonts.mono(12, .regular))
                    .foregroundColor(Palette.textMuted)
            }
            Text(event.label)
                .font(Fonts.body(15, .semibold))
                .foregroundColor(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if !event.mac.isEmpty && event.mac != "—" {
                Text(event.mac)
                    .font(Fonts.mono(12, .regular))
                    .foregroundColor(Palette.textSecondary)
                    .textSelection(.enabled)
            }
            if !event.detail.isEmpty {
                Text(event.detail)
                    .font(Fonts.mono(12, .regular))
                    .foregroundColor(Palette.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(tint: event.tier.rank >= Tier.ALERT.rank ? event.tier.color : nil)
    }
}

// MARK: - Settings

struct SettingsScreen: View {
    @EnvironmentObject var link: LinkManager

    var body: some View {
        Page(title: "Settings") {
            VStack(alignment: .leading, spacing: 16) {
                Eyebrow(text: "Alerts")
                Toggle(isOn: $link.voiceEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Speak alerts")
                            .font(Fonts.body(16, .semibold))
                            .foregroundColor(Palette.textPrimary)
                        Text("Plays through the car speakers when connected")
                            .font(Fonts.body(13))
                            .foregroundColor(Palette.textMuted)
                    }
                }
                .tint(Palette.accent)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Notify and speak from")
                        .font(Fonts.body(16, .semibold))
                        .foregroundColor(Palette.textPrimary)
                    Picker("Notify from", selection: $link.notifyThreshold) {
                        ForEach(Tier.thresholds) { tier in
                            Text(tier.title).tag(tier)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("Every detection still shows in Live and Alerts.")
                        .font(Fonts.body(13))
                        .foregroundColor(Palette.textMuted)
                }

                Button(action: link.sendTestAlert) {
                    Text("Send test alert")
                        .font(Fonts.body(15, .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: Radius.md).fill(Palette.accent))
                }
            }
            .card()
        }
    }
}
