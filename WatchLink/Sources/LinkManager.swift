import Foundation
import CoreBluetooth
import UserNotifications
import AVFoundation

/// Connects to watch_kali.py over Bluetooth LE and mirrors its terminal:
/// status line, live table, and every alert.
///
/// Background behaviour: the app declares the bluetooth-central background
/// mode and uses state restoration, so iOS keeps the connection and wakes the
/// app for incoming data even when it's not on screen.
final class LinkManager: NSObject, ObservableObject {

    // Must match PHONE_LINK_SERVICE_UUID / PHONE_LINK_ALERT_CHAR_UUID in watch_kali.py.
    static let serviceUUID = CBUUID(string: "24FB94A9-84BA-4DC4-8031-59F5145EBFA2")
    static let alertCharUUID = CBUUID(string: "24FB94AA-84BA-4DC4-8031-59F5145EBFA2")

    enum LinkState: Equatable {
        case bluetoothOff, unauthorized, searching, connecting, connected
    }

    @Published private(set) var linkState: LinkState = .searching
    @Published private(set) var status = ScannerStatus()
    @Published private(set) var lastHeard: Date?
    @Published private(set) var rows: [TableRow] = []
    @Published private(set) var alerts: [AlertEvent] = []
    @Published private(set) var flashTier: Tier?
    @Published private(set) var flashUntil: Date = .distantPast

    @Published var voiceEnabled: Bool {
        didSet { UserDefaults.standard.set(voiceEnabled, forKey: "voiceEnabled") }
    }
    @Published var notifyThreshold: Tier {
        didSet { UserDefaults.standard.set(notifyThreshold.rawValue, forKey: "notifyThreshold") }
    }

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private let speech = AVSpeechSynthesizer()
    private var chunkBuffer = Data()
    private var rowsByMac: [String: TableRow] = [:]
    private var rowOrder: [String] = []
    private static let maxAlerts = 500
    private static let flashSeconds: TimeInterval = 3

    override init() {
        let defaults = UserDefaults.standard
        voiceEnabled = defaults.object(forKey: "voiceEnabled") as? Bool ?? true
        notifyThreshold = Tier(rawValue: defaults.string(forKey: "notifyThreshold") ?? "") ?? .MED
        super.init()
        speech.delegate = self
        central = CBCentralManager(
            delegate: self,
            queue: nil,
            options: [
                CBCentralManagerOptionRestoreIdentifierKey: "watchlink.central",
                CBCentralManagerOptionShowPowerAlertKey: true,
            ]
        )
    }

    // MARK: - Public actions

    /// Drops the current connection attempt and searches again.
    func reconnect() {
        if let p = peripheral {
            central.cancelPeripheralConnection(p)
        }
        peripheral = nil
        startSearching()
    }

    func clearAlerts() {
        alerts.removeAll()
    }

    /// Plays a fake alert through the full path (list, flash, notification,
    /// voice) so sound and notifications can be checked without the scanner.
    func sendTestAlert() {
        handleAlert(tier: .HIGH, label: "Test alert [this is only a test]", mac: "00:00:00:00:00:00",
                    source: "TEST", detail: "RSSI -50")
    }

    // MARK: - Connection

    private func startSearching() {
        guard central.state == .poweredOn else { return }
        if let known = central.retrieveConnectedPeripherals(withServices: [Self.serviceUUID]).first {
            connect(known)
            return
        }
        linkState = .searching
        central.scanForPeripherals(withServices: [Self.serviceUUID], options: nil)
    }

    private func connect(_ p: CBPeripheral) {
        central.stopScan()
        peripheral = p
        p.delegate = self
        linkState = .connecting
        chunkBuffer.removeAll()
        central.connect(p, options: nil)
    }

    // MARK: - Chunk reassembly

    /// Each notification: 1 flag byte (bit0 first, bit1 last) + JSON bytes.
    private func receiveChunk(_ data: Data) {
        guard let flags = data.first else { return }
        let body = data.dropFirst()
        if flags & 0x01 != 0 {
            chunkBuffer = Data(body)
        } else if chunkBuffer.isEmpty {
            return // missed the start of this message; wait for the next one
        } else {
            chunkBuffer.append(body)
        }
        if flags & 0x02 != 0 {
            let complete = chunkBuffer
            chunkBuffer.removeAll()
            if let msg = try? JSONDecoder().decode(WireMessage.self, from: complete) {
                handle(msg)
            }
        }
    }

    // MARK: - Messages

    private func handle(_ msg: WireMessage) {
        lastHeard = Date()
        switch msg.t {
        case "S":
            status = ScannerStatus(ble: msg.b ?? "—", bleDevices: msg.bn ?? 0,
                                   wifi: msg.w ?? "—", wifiPackets: msg.wp ?? 0,
                                   wifiDevices: msg.wn ?? 0, detections: msg.n ?? 0)
        case "K":
            rowOrder = msg.k ?? []
            let keep = Set(rowOrder)
            rowsByMac = rowsByMac.filter { keep.contains($0.key) }
            publishRows()
        case "R":
            guard let mac = msg.m else { return }
            var row = rowsByMac[mac] ?? TableRow(mac: mac)
            row.source = msg.s ?? row.source
            row.tier = Tier.from(msg.r)
            row.label = msg.l ?? row.label
            row.isBackground = (msg.g ?? 0) != 0
            rowsByMac[mac] = row
            if !rowOrder.contains(mac) { rowOrder.insert(mac, at: 0) }
            publishRows()
        case "P":
            for item in msg.p ?? [] where item.count >= 4 {
                let mac = item[0]
                var row = rowsByMac[mac] ?? TableRow(mac: mac)
                row.time = item[1]
                row.rate = item[2]
                row.detail = item[3]
                rowsByMac[mac] = row
            }
            publishRows()
        case "A":
            handleAlert(tier: Tier.from(msg.r), label: msg.l ?? "Unknown device",
                        mac: msg.m ?? "", source: msg.s ?? "", detail: msg.x ?? "")
        default:
            break
        }
    }

    private func publishRows() {
        rows = rowOrder.compactMap { rowsByMac[$0] }
    }

    private func handleAlert(tier: Tier, label: String, mac: String, source: String, detail: String) {
        let event = AlertEvent(tier: tier, label: label, mac: mac, source: source, detail: detail, date: Date())
        alerts.insert(event, at: 0)
        if alerts.count > Self.maxAlerts {
            alerts.removeLast(alerts.count - Self.maxAlerts)
        }
        // Flash like the terminal does, but never let a lower tier replace a
        // higher one that is still flashing.
        let now = Date()
        if now >= flashUntil || tier.rank >= (flashTier?.rank ?? 0) {
            flashTier = tier
            flashUntil = now.addingTimeInterval(Self.flashSeconds)
        }
        guard tier.rank >= notifyThreshold.rank else { return }
        postNotification(event)
        if voiceEnabled {
            speak("\(tier.title). \(Self.spokenLabel(label))")
        }
    }

    /// "Cradlepoint router [model IBR1700: FirstNet ...] [cluster ...]"
    /// -> "Cradlepoint router, IBR1700". Full text is shown on screen; this
    /// is just what gets read aloud.
    static func spokenLabel(_ label: String) -> String {
        let base = label.components(separatedBy: " [").first ?? label
        for marker in ["[model ", "[hardware fingerprint: "] {
            if let range = label.range(of: marker) {
                let rest = label[range.upperBound...]
                let model = rest.prefix(while: { $0.isLetter || $0.isNumber || $0 == "/" })
                if !model.isEmpty && !base.contains(model) {
                    return "\(base), \(model)"
                }
            }
        }
        return base
    }

    private func postNotification(_ event: AlertEvent) {
        let content = UNMutableNotificationContent()
        content.title = "\(event.tier.title) · \(event.source)"
        content.body = event.label
        content.sound = .default
        content.interruptionLevel = .active
        let request = UNNotificationRequest(identifier: event.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func speak(_ text: String) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .voicePrompt,
                                    options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try session.setActive(true)
        } catch {
            return
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = 0.52
        speech.speak(utterance)
    }
}

// MARK: - CBCentralManagerDelegate

extension LinkManager: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if let p = peripheral {
                switch p.state {
                case .connected:
                    linkState = .connected
                    p.discoverServices([Self.serviceUUID])
                case .connecting:
                    linkState = .connecting
                default:
                    connect(p)
                }
            } else {
                startSearching()
            }
        case .unauthorized:
            linkState = .unauthorized
        default:
            linkState = .bluetoothOff
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        if let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
           let p = restored.first {
            peripheral = p
            p.delegate = self
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        linkState = .connected
        peripheral.discoverServices([Self.serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        self.peripheral = nil
        startSearching()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        // A pending connect never times out: iOS reconnects on its own as
        // soon as the scanner is back in range, even in the background.
        linkState = .connecting
        chunkBuffer.removeAll()
        central.connect(peripheral, options: nil)
    }
}

// MARK: - CBPeripheralDelegate

extension LinkManager: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else { return }
        peripheral.discoverCharacteristics([Self.alertCharUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let ch = service.characteristics?.first(where: { $0.uuid == Self.alertCharUUID }) else { return }
        peripheral.setNotifyValue(true, for: ch)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value else { return }
        receiveChunk(data)
    }
}

// MARK: - AVSpeechSynthesizerDelegate

extension LinkManager: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        if !synthesizer.isSpeaking {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
