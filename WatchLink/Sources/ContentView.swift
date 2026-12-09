import SwiftUI

struct ContentView: View {
    @EnvironmentObject var link: LinkManager

    var body: some View {
        ZStack {
            Palette.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    LinkStatusCard()
                    if let latest = link.alerts.first {
                        LatestAlertCard(event: latest)
                    }
                    SettingsCard()
                    RecentAlertsCard()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Watch Link")
                .font(Fonts.display(30, .bold))
                .tracking(-0.6)
                .foregroundColor(Palette.textPrimary)
            Spacer()
            Button(action: link.sendTestAlert) {
                Text("Test")
                    .font(Fonts.body(14, .semibold))
                    .foregroundColor(Palette.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().stroke(Palette.border, lineWidth: 1))
            }
        }
        .padding(.top, 8)
    }
}

// MARK: - Link status

struct LinkStatusCard: View {
    @EnvironmentObject var link: LinkManager

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Eyebrow(text: "Scanner link")
                    Spacer()
                    Pill(text: stateText, color: stateColor)
                }
                HStack(alignment: .top, spacing: 12) {
                    metric(label: "Last heard", value: heartbeatAge(now: context.date))
                    metric(label: "Detections", value: "\(link.detectionCount)")
                }
                VStack(alignment: .leading, spacing: 6) {
                    statusRow("WiFi", link.wifiStatus)
                    statusRow("Bluetooth", link.bleStatus)
                }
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
            .card()
        }
    }

    private var stateText: String {
        switch link.linkState {
        case .connected: return "Connected"
        case .connecting: return "Reconnecting"
        case .searching: return "Searching"
        case .bluetoothOff: return "Bluetooth off"
        case .unauthorized: return "No permission"
        }
    }

    private var stateColor: Color {
        switch link.linkState {
        case .connected: return Palette.positive
        case .connecting, .searching: return Palette.caution
        case .bluetoothOff, .unauthorized: return Palette.negative
        }
    }

    private func heartbeatAge(now: Date) -> String {
        guard let hb = link.lastHeartbeat else { return "—" }
        let s = max(0, Int(now.timeIntervalSince(hb)))
        if s < 60 { return "\(s)s" }
        return "\(s / 60)m"
    }

    private func metric(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: label)
            Text(value)
                .font(Fonts.mono(26, .bold))
                .foregroundColor(Palette.textPrimary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.md).fill(Palette.surfaceRaised))
    }

    private func statusRow(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
                .font(Fonts.body(14, .medium))
                .foregroundColor(Palette.textSecondary)
            Spacer()
            Text(value)
                .font(Fonts.mono(13, .regular))
                .foregroundColor(Palette.textPrimary)
                .lineLimit(1)
        }
    }
}

// MARK: - Latest alert

struct LatestAlertCard: View {
    let event: AlertEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Eyebrow(text: "Latest", color: event.tier.color)
                Spacer()
                Text(event.date, style: .relative)
                    .font(Fonts.mono(13, .regular))
                    .foregroundColor(Palette.textMuted)
            }
            Text(event.tier.title)
                .font(Fonts.display(40, .bold))
                .tracking(-1.2)
                .foregroundColor(event.tier.color)
            Text(event.label)
                .font(Fonts.body(18, .semibold))
                .foregroundColor(Palette.textPrimary)
            if !event.source.isEmpty || !event.detail.isEmpty {
                Text([event.source, event.detail].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Fonts.mono(13, .regular))
                    .foregroundColor(Palette.textSecondary)
            }
        }
        .card(tint: event.tier.color)
    }
}

// MARK: - Settings

struct SettingsCard: View {
    @EnvironmentObject var link: LinkManager

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
                Text("Notify from")
                    .font(Fonts.body(16, .semibold))
                    .foregroundColor(Palette.textPrimary)
                Picker("Notify from", selection: $link.notifyThreshold) {
                    ForEach(Tier.thresholds) { tier in
                        Text(tier.title).tag(tier)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .card()
    }
}

// MARK: - Recent alerts

struct RecentAlertsCard: View {
    @EnvironmentObject var link: LinkManager

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Eyebrow(text: "Recent")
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
                    .padding(.vertical, 8)
            } else {
                ForEach(link.alerts.prefix(50)) { event in
                    AlertRow(event: event)
                    if event.id != link.alerts.prefix(50).last?.id {
                        Divider().background(Palette.border)
                    }
                }
            }
        }
        .card()
    }
}

struct AlertRow: View {
    let event: AlertEvent

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Pill(text: event.tier.title, color: event.tier.color)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.label)
                    .font(Fonts.body(15, .semibold))
                    .foregroundColor(Palette.textPrimary)
                Text(event.source.isEmpty ? " " : event.source)
                    .font(Fonts.mono(12, .regular))
                    .foregroundColor(Palette.textMuted)
            }
            Spacer()
            Text(event.date, format: .dateTime.hour().minute().second())
                .font(Fonts.mono(12, .regular))
                .foregroundColor(Palette.textMuted)
        }
        .padding(.vertical, 4)
    }
}
