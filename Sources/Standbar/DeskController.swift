import CoreBluetooth
import Foundation

/// Finds, connects to and moves a standing desk over Bluetooth LE.
/// The brand-specific bytes live in DeskDrivers.swift.
final class DeskController: NSObject, ObservableObject {
    enum State: Equatable { case bluetoothOff, unauthorized, idle, scanning, connecting, connected }

    struct Found: Identifiable { let id: UUID; let name: String; let brand: String; let peripheral: CBPeripheral }

    /// Every service any supported brand uses.
    private static let allServices = LinakDriver.services + JiecangDriver.services
    private static let allCharacteristics = LinakDriver.characteristics + JiecangDriver.characteristics

    // MARK: Published state
    @Published private(set) var state: State = .idle
    @Published private(set) var status = "Not connected"
    @Published private(set) var found: [Found] = []
    @Published private(set) var reading: HeightReading?
    @Published private(set) var brandName: String?
    /// Moving to a saved height (not hold-to-move).
    @Published private(set) var isMoving = false
    /// Show "press the Bluetooth button on your desk": while setting up a desk for the first
    /// time, when a search finds nothing, when connecting fails, or when a reconnect takes long.
    /// Not during a quick automatic reconnect to the remembered desk.
    @Published private(set) var showPairingHint = false

    @Published var baseCm: Double { didSet { defaults.set(baseCm, forKey: "base") } }
    @Published var sit: Double?   { didSet { defaults.set(sit, forKey: "sit") } }
    @Published var stand: Double? { didSet { defaults.set(stand, forKey: "stand") } }

    /// "I don't have a Bluetooth desk": Bluetooth isn't used at all, so macOS doesn't ask for it.
    @Published var noDesk: Bool {
        didSet {
            guard noDesk != oldValue else { return }
            defaults.set(noDesk, forKey: "noDesk")
            if noDesk {
                central?.stopScan()
                disconnect()
                found = []
                state = .idle
                status = "Not connected"
                showPairingHint = false
            } else if central == nil {
                central = CBCentralManager(delegate: self, queue: .main)
            } else {
                centralManagerDidUpdateState(central!)
            }
        }
    }

    var heightCm: Double? {
        switch reading {
        case .linakOffset(let raw): return baseCm + Double(raw) / 100
        case .absolute(let cm): return cm
        case nil: return nil
        }
    }
    var canMoveToHeight: Bool { (driver?.canMoveToHeight ?? false) && heightCm != nil }
    /// Whether the "lowest height" setting matters for this desk (unknown desk: show it).
    var usesBaseHeight: Bool { driver?.usesBaseHeight ?? true }
    var deviceName: String { peripheral?.name ?? "desk" }

    private let defaults = UserDefaults.standard
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var driver: DeskDriver?
    private var holdTimer: Timer?
    private var moveTimer: Timer?
    private var userDisconnected = false

    private var savedDeskID: UUID? {
        get { defaults.string(forKey: "deskID").flatMap(UUID.init) }
        set { defaults.set(newValue?.uuidString, forKey: "deskID") }
    }

    override init() {
        baseCm = defaults.object(forKey: "base") as? Double ?? 62.0
        sit = defaults.object(forKey: "sit") as? Double
        stand = defaults.object(forKey: "stand") as? Double
        noDesk = defaults.bool(forKey: "noDesk")
        super.init()
        if !noDesk { central = CBCentralManager(delegate: self, queue: .main) }
    }

    // MARK: Connection

    /// Reconnects to the remembered desk, or scans for desks nearby.
    func connect() {
        guard !noDesk, let central, central.state == .poweredOn else { return }
        userDisconnected = false
        if let id = savedDeskID, let p = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(to: p)
        } else {
            startScan()
        }
    }

    func startScan() {
        guard !noDesk, let central, central.state == .poweredOn else { return }
        found = []
        state = .scanning
        status = "Looking for desks…"
        showPairingHint = true
        // Some desks don't advertise their service, so scan everything and filter.
        central.scanForPeripherals(withServices: nil, options: nil)
        // Also list desks macOS is already connected to (they stop advertising).
        for p in central.retrieveConnectedPeripherals(withServices: Self.allServices) { add(p, brand: "Desk") }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.state == .scanning else { return }
            self.central?.stopScan()
            self.state = .idle
            self.status = self.found.isEmpty ? "No desk found. Is it nearby and awake?" : "Choose your desk"
        }
    }

    func connect(to p: CBPeripheral) {
        guard !noDesk, let central else { return }
        central.stopScan()
        userDisconnected = false
        peripheral = p
        p.delegate = self
        state = .connecting
        status = "Connecting to \(p.name ?? "desk")…"
        showPairingHint = p.identifier != savedDeskID
        central.connect(p, options: nil)
        // Connect requests don't time out; if it's taking long, the desk may need pairing again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.state == .connecting, self.peripheral === p else { return }
            self.showPairingHint = true
        }
    }

    func disconnect() {
        userDisconnected = true
        showPairingHint = false
        stopAll()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
    }

    func forgetDesk() {
        disconnect()
        savedDeskID = nil
        peripheral = nil
        status = "Desk forgotten"
    }

    private func add(_ p: CBPeripheral, name: String? = nil, brand: String) {
        guard !found.contains(where: { $0.id == p.identifier }) else { return }
        found.append(Found(id: p.identifier, name: name ?? p.name ?? "Desk", brand: brand, peripheral: p))
    }

    private func resetLink() {
        driver = nil
        brandName = nil
        reading = nil
        holdTimer?.invalidate(); holdTimer = nil
        moveTimer?.invalidate(); moveTimer = nil
        isMoving = false
    }

    // MARK: Moving

    private var ready: DeskDriver? { state == .connected ? driver : nil }

    /// Hold-to-move: the desk needs repeated commands while the button is held.
    func startHold(up: Bool) {
        guard let d = ready else { return }
        stopAll()
        d.beginMove()
        d.sendMove(up: up)
        let t = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in self?.ready?.sendMove(up: up) }
        RunLoop.main.add(t, forMode: .common)
        holdTimer = t
    }

    func endHold() {
        if holdTimer != nil { stopAll() }
    }

    func stopAll() {
        holdTimer?.invalidate(); holdTimer = nil
        moveTimer?.invalidate(); moveTimer = nil
        if isMoving { isMoving = false }
        guard let d = ready else { return }
        d.stop()
        status = "Connected to \(deviceName)"
    }

    func move(to targetCm: Double) {
        guard let d = ready, d.canMoveToHeight else { status = "This desk does not support move-to-height"; return }
        guard let start = heightCm else { status = "Waiting for the desk's height…"; return }
        stopAll()
        guard abs(start - targetCm) > d.moveTolerance else { return }
        let goingUp = targetCm > start
        status = String(format: "Moving to %.1f cm…", targetCm)
        d.beginMove()
        let started = Date()
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, let d = self.ready, let h = self.heightCm else { self?.stopAll(); return }
            let arrived = goingUp ? h >= targetCm - d.moveTolerance : h <= targetCm + d.moveTolerance
            if arrived || Date().timeIntervalSince(started) > 60 { self.stopAll(); return }
            d.moveStep(toward: targetCm, from: h, baseCm: self.baseCm)
        }
        RunLoop.main.add(t, forMode: .common)
        moveTimer = t
        isMoving = true
        t.fire()
    }

    #if DEBUG
    /// For menu snapshots only: pretend a desk is connected at this height.
    func debugFakeConnected(heightCm: Double) {
        state = .connected
        reading = .absolute(heightCm)
    }

    func debugFakeSearching() {
        noDesk = false
        state = .scanning
        status = "Looking for desks…"
        showPairingHint = true
    }
    #endif

    func saveSit() { sit = heightCm }
    func saveStand() { stand = heightCm }
}

// MARK: - CBCentralManagerDelegate

extension DeskController: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard !noDesk else { return }
        switch central.state {
        case .poweredOn:
            state = .idle
            status = "Not connected"
            showPairingHint = false
            if savedDeskID != nil { connect() }
        case .unauthorized:
            state = .unauthorized
            status = "Allow Bluetooth in System Settings › Privacy & Security › Bluetooth"
        case .poweredOff:
            resetLink()
            state = .bluetoothOff
            status = "Bluetooth is off"
        default:
            state = .bluetoothOff
            status = "Bluetooth is not available"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String: Any], rssi RSSI: NSNumber) {
        let name = (ad[CBAdvertisementDataLocalNameKey] as? String) ?? p.name
        let uuids = (ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let lower = name?.lowercased() ?? ""
        let brand: String
        if uuids.contains(LinakDriver.svcControl) || lower.hasPrefix("desk") {
            brand = "Linak"
        } else if uuids.contains(where: JiecangDriver.services.contains) || lower.contains("uplift") || lower.contains("jcp") || lower.contains("desky") {
            brand = "Jiecang"
        } else {
            return
        }
        add(p, name: name, brand: brand)
        status = "Choose your desk"
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        status = "Setting up…"
        p.discoverServices(Self.allServices)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        resetLink()
        state = .idle
        status = "Could not connect: \(error?.localizedDescription ?? "unknown error")"
        showPairingHint = true
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        resetLink()
        state = .idle
        status = "Disconnected"
        // Desk went to sleep or out of range: quietly try again (connect requests don't time out).
        if !userDisconnected, !noDesk, p.identifier == savedDeskID {
            state = .connecting
            status = "Reconnecting…"
            showPairingHint = false
            central.connect(p, options: nil)
        }
    }
}

// MARK: - CBPeripheralDelegate

extension DeskController: CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        let services = p.services ?? []
        // Pick the driver from the services the desk actually has.
        if services.contains(where: { $0.uuid == LinakDriver.svcControl }) {
            driver = LinakDriver(peripheral: p)
        } else if services.contains(where: { JiecangDriver.services.contains($0.uuid) }) {
            driver = JiecangDriver(peripheral: p)
        } else {
            status = "This doesn't look like a supported desk"
            central?.cancelPeripheralConnection(p)
            return
        }
        brandName = driver?.brandName
        for s in services { p.discoverCharacteristics(Self.allCharacteristics, for: s) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard let d = driver else { return }
        for c in s.characteristics ?? [] { d.take(c) }
        if d.isReady, state != .connected {
            state = .connected
            savedDeskID = p.identifier
            status = "Connected to \(deviceName)"
            showPairingHint = false
            d.didBecomeReady()
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        if let r = driver?.didUpdate(c) { reading = r }
    }
}
