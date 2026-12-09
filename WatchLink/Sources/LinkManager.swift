import Foundation
import CoreBluetooth
import UserNotifications
import AVFoundation

/// Connects to watch_kali.py over Bluetooth LE and turns its messages into
/// on-screen alerts, notifications and (optionally) spoken alerts.
///
/// Background behaviour: the app declares the bluetooth-central background
/// mode and uses state restoration, so iOS keeps the connection and wakes the
/// app for each incoming alert even when it's not on screen.
final class LinkManager: NSObject, ObservableObject {

    // Must match PHONE_LINK_SERVICE_UUID / PHONE_LINK_ALERT_CHAR_UUID in watch_kali.py.
    static let serviceUUID = CBUUID(string: "24FB94A9-84BA-4DC4-8031-59F5145EBFA2")
    static let alertCharUUID = CBUUID(string: "24FB94AA-84BA-4DC4-8031-59F5145EBFA2")

    enum LinkState: Equatable {
        case bluetoothOff, unauthorized, searching, connecting, connected
    }

    @Published private(set) var linkState: LinkState = .searching
    @Published private(set) var alerts: [AlertEvent] = []
    @Published private(set) var lastHeartbeat: Date?
    @Published private(set) var wifiStatus: String = "—"
    @Published private(set) var bleStatus: String = "—"
    @Published private(set) var detectionCount: Int = 0

    @Published var voiceEnabled: Bool {
        didSet { UserDefaults.standard.set(voiceEnabled, forKey: "voiceEnabled") }
    }
    @Published var notifyThreshold: Tier {
        didSet { UserDefaults.standard.set(notifyThreshold.rawValue, forKey: "notifyThreshold") }
    }

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private let speech = AVSpeechSynthesizer()
    private static let maxAlerts = 200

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

    /// Plays a fake alert through the full path (list, notification, voice),
    /// so sound and notifications can be checked without the scanner.
    func sendTestAlert() {
        handle(WireMessage(t: "HIGH", l: "Test alert", s: "TEST", x: nil, w: nil, b: nil, n: nil))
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
        central.connect(p, options: nil)
    }

    // MARK: - Messages

    private func handle(_ data: Data) {
        guard let msg = try? JSONDecoder().decode(WireMessage.self, from: data) else { return }
        handle(msg)
    }

    private func handle(_ msg: WireMessage) {
        if msg.t == "HB" {
            lastHeartbeat = Date()
            wifiStatus = msg.w ?? "—"
            bleStatus = msg.b ?? "—"
            detectionCount = msg.n ?? detectionCount
            return
        }
        let tier = Tier(rawValue: msg.t) ?? .LOW
        let event = AlertEvent(tier: tier,
                               label: msg.l ?? "Unknown device",
                               source: msg.s ?? "",
                               detail: msg.x ?? "",
                               date: Date())
        alerts.insert(event, at: 0)
        if alerts.count > Self.maxAlerts {
            alerts.removeLast(alerts.count - Self.maxAlerts)
        }
        guard tier.rank >= notifyThreshold.rank else { return }
        postNotification(event)
        if voiceEnabled {
            speak("\(tier.title). \(event.label)")
        }
    }

    private func postNotification(_ event: AlertEvent) {
        let content = UNMutableNotificationContent()
        content.title = event.tier.title
        content.body = event.source.isEmpty ? event.label : "\(event.label) · \(event.source)"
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
        handle(data)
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
