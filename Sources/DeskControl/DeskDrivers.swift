import CoreBluetooth
import Foundation

/// What a desk reports about its height.
enum HeightReading {
    case linakOffset(Int)   // 0.1 mm above the desk's lowest position (add the "lowest height" setting)
    case absolute(Double)   // cm
}

/// One desk brand's Bluetooth protocol. DeskController handles scanning, connecting and timing;
/// a driver only knows its own characteristics and bytes.
protocol DeskDriver: AnyObject {
    /// Shown in Settings.
    var brandName: String { get }
    /// True once the characteristics needed to move and read height are found.
    var isReady: Bool { get }
    /// Whether Sit/Stand (move to a height) is available.
    var canMoveToHeight: Bool { get }
    /// How close to the target counts as arrived, in cm.
    var moveTolerance: Double { get }
    /// Whether the "lowest height" setting applies (Linak reports height as an offset).
    var usesBaseHeight: Bool { get }

    func take(_ c: CBCharacteristic)
    func didBecomeReady()
    func didUpdate(_ c: CBCharacteristic) -> HeightReading?

    /// Called once before a hold or a move.
    func beginMove()
    /// One "move" command; repeated while a button is held.
    func sendMove(up: Bool)
    func stop()
    /// One step of moving toward a target height; repeated until arrived.
    func moveStep(toward targetCm: Double, from currentCm: Double, baseCm: Double)
}

extension CBPeripheral {
    func send(_ bytes: [UInt8], to c: CBCharacteristic?) {
        guard let c else { return }
        let type: CBCharacteristicWriteType = c.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        writeValue(Data(bytes), for: c, type: type)
    }
}

// MARK: - Linak (IKEA Idåsen and other Linak desks)
// Protocol as documented by community projects such as idasen-controller / linak-controller.

final class LinakDriver: DeskDriver {
    static let svcControl = CBUUID(string: "99fa0001-338a-1024-8a49-009c0215f78a")
    static let chrControl = CBUUID(string: "99fa0002-338a-1024-8a49-009c0215f78a")
    static let svcDPG     = CBUUID(string: "99fa0010-338a-1024-8a49-009c0215f78a")
    static let svcOutput  = CBUUID(string: "99fa0020-338a-1024-8a49-009c0215f78a")
    static let chrHeight  = CBUUID(string: "99fa0021-338a-1024-8a49-009c0215f78a")
    static let svcInput   = CBUUID(string: "99fa0030-338a-1024-8a49-009c0215f78a")
    static let chrInput   = CBUUID(string: "99fa0031-338a-1024-8a49-009c0215f78a")

    static let services = [svcControl, svcDPG, svcOutput, svcInput]
    static let characteristics = [chrControl, chrHeight, chrInput]

    private static let cmdUp: UInt16 = 71, cmdDown: UInt16 = 70, cmdStop: UInt16 = 255, cmdWakeup: UInt16 = 254
    private static let inputStop: UInt16 = 0x8001

    private let p: CBPeripheral
    private var control, input, height: CBCharacteristic?

    init(peripheral: CBPeripheral) { p = peripheral }

    let brandName = "Linak (IKEA Idåsen and others)"
    var isReady: Bool { control != nil && height != nil }
    var canMoveToHeight: Bool { input != nil }
    let moveTolerance = 0.3
    let usesBaseHeight = true

    private func write(_ c: CBCharacteristic?, _ v: UInt16) { p.send([UInt8(v & 0xff), UInt8(v >> 8)], to: c) }

    func take(_ c: CBCharacteristic) {
        switch c.uuid {
        case Self.chrControl: control = c
        case Self.chrInput: input = c
        case Self.chrHeight:
            height = c
            p.setNotifyValue(true, for: c)
        default: break
        }
    }

    func didBecomeReady() { if let height { p.readValue(for: height) } }

    func didUpdate(_ c: CBCharacteristic) -> HeightReading? {
        guard c.uuid == Self.chrHeight, let d = c.value, d.count >= 2 else { return nil }
        return .linakOffset(Int(UInt16(d[d.startIndex]) | UInt16(d[d.startIndex + 1]) << 8))
    }

    func beginMove() {
        write(control, Self.cmdWakeup)
        write(control, Self.cmdStop)
    }

    func sendMove(up: Bool) { write(control, up ? Self.cmdUp : Self.cmdDown) }

    func stop() {
        write(control, Self.cmdStop)
        if input != nil { write(input, Self.inputStop) }
    }

    func moveStep(toward targetCm: Double, from currentCm: Double, baseCm: Double) {
        write(input, UInt16(clamping: Int(((targetCm - baseCm) * 100).rounded())))
    }
}

// MARK: - Jiecang (Uplift with the Uplift Connect adapter, Desky, Omnidesk, Maidesite, …)
// Community-documented protocol (librick/uplift-ble, C-Lock/desk_control, uplift_desk_controller_app,
// gabe565's Uplift wiki). Frames: F1 F1 <op> <len> <payload> <sum> 7E to the desk,
// F2 F2 <op> <len> <payload> <sum> 7E from it; sum = (op + len + payload) mod 256.
// EXPERIMENTAL: not tested on real hardware by the author.

final class JiecangDriver: DeskDriver {
    /// Known service variants: (service, write characteristic, notify characteristic).
    static let variants: [(svc: CBUUID, write: CBUUID, notify: CBUUID)] = [
        (CBUUID(string: "FF12"), CBUUID(string: "FF01"), CBUUID(string: "FF02")),
        (CBUUID(string: "FE60"), CBUUID(string: "FE61"), CBUUID(string: "FE62")),
    ]
    static var services: [CBUUID] { variants.map(\.svc) }
    static var characteristics: [CBUUID] { variants.flatMap { [$0.write, $0.notify] } }

    private enum Op {
        static let up: UInt8 = 0x01, down: UInt8 = 0x02, sync: UInt8 = 0x07, units: UInt8 = 0x0E, stop: UInt8 = 0x2B
    }

    private let p: CBPeripheral
    private var writeChr, notifyChr: CBCharacteristic?
    private var inches: Bool?          // from the desk's unit setting (0x0E)
    private var buffer: [UInt8] = []

    init(peripheral: CBPeripheral) { p = peripheral }

    let brandName = "Jiecang (Uplift, Desky and others) — experimental"
    var isReady: Bool { writeChr != nil && notifyChr != nil }
    let canMoveToHeight = true     // done by holding up/down until the height is reached
    let moveTolerance = 0.6        // the desk coasts a little after stop
    let usesBaseHeight = false

    private func send(_ op: UInt8, _ payload: [UInt8] = []) {
        let len = UInt8(payload.count)
        let sum = UInt8(truncatingIfNeeded: payload.reduce(Int(op) + Int(len)) { $0 + Int($1) })
        p.send([0xF1, 0xF1, op, len] + payload + [sum, 0x7E], to: writeChr)
    }

    func take(_ c: CBCharacteristic) {
        if Self.variants.contains(where: { $0.write == c.uuid }) { writeChr = c }
        if Self.variants.contains(where: { $0.notify == c.uuid }) {
            notifyChr = c
            p.setNotifyValue(true, for: c)
        }
    }

    func didBecomeReady() {
        send(Op.units)   // ask for cm / inches
        send(Op.sync)    // ask the desk to report its state, including height
    }

    func didUpdate(_ c: CBCharacteristic) -> HeightReading? {
        guard c.uuid == notifyChr?.uuid, let d = c.value else { return nil }
        buffer += d
        var reading: HeightReading?
        // Parse every complete frame in the buffer.
        while true {
            guard let start = buffer.indices.first(where: { $0 + 1 < buffer.count && buffer[$0] == 0xF2 && buffer[$0 + 1] == 0xF2 }) else {
                buffer = buffer.last == 0xF2 ? [0xF2] : []
                break
            }
            if start > 0 { buffer.removeFirst(start) }
            guard buffer.count >= 4 else { break }
            let op = buffer[2], len = Int(buffer[3]), total = 4 + len + 2
            guard buffer.count >= total else { break }
            let payload = Array(buffer[4..<(4 + len)])
            let sum = UInt8(truncatingIfNeeded: payload.reduce(Int(op) + len) { $0 + Int($1) })
            let valid = buffer[4 + len] == sum && buffer[total - 1] == 0x7E
            buffer.removeFirst(valid ? total : 2)
            guard valid else { continue }

            switch op {
            case 0x01 where payload.count >= 2:   // height, tenths of the display unit, big-endian
                let v = Double(Int(payload[0]) << 8 | Int(payload[1])) / 10
                // If the desk didn't say, tell units apart by range: ~23–52 in vs ~60–130 cm.
                let isInches = inches ?? (v < 56)
                reading = .absolute(isInches ? v * 2.54 : v)
            case Op.units where payload.count >= 1:
                inches = payload[0] == 0x01
            default:
                break
            }
        }
        return reading
    }

    func beginMove() {}

    func sendMove(up: Bool) { send(up ? Op.up : Op.down) }

    func stop() { send(Op.stop) }

    func moveStep(toward targetCm: Double, from currentCm: Double, baseCm: Double) {
        send(targetCm > currentCm ? Op.up : Op.down)
    }
}
