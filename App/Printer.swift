import Foundation
import CoreBluetooth

@MainActor
final class Printer: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    static let virtualService = CBUUID(string:"A7318001-842E-4F73-9D4B-24DE879A7100")
    static let virtualInput = CBUUID(string:"A7318002-842E-4F73-9D4B-24DE879A7100")
    static let fastService = CBUUID(string:"A7318011-842E-4F73-9D4B-24DE879A7100")
    static let fastInput = CBUUID(string:"A7318012-842E-4F73-9D4B-24DE879A7100")
    private var includeComputers = false
    private var virtualOnly = Set<UUID>()
    private var central: CBCentralManager!
    private var nearby: [UUID:CBPeripheral] = [:]
    private var names: [UUID:String] = [:]
    private var device: CBPeripheral?
    private var write: CBCharacteristic?
    private var pending = 0
    private var choices: [CBCharacteristic] = []
    private var failure: String?
    private enum WriteEvent { case capacity, acknowledgement }
    private var waiter: (WriteEvent,CheckedContinuation<Void,Error>)?
    private var timer: Task<Void,Never>?
    private var fast: Bool { write?.uuid == Self.fastInput && write?.service?.uuid == Self.fastService }
    private var scanning = false
    var changed: (() -> Void)?
    var ready: Bool { device?.state == .connected && write != nil }
    var virtual: Bool { fast || write?.uuid == Self.virtualInput }
    var state: Object {
        ["connected":ready, "scanning":scanning, "virtual":virtual, "fast":fast,
         "name":device.flatMap { names[$0.identifier] } ?? "FlashLabel A318BT",
         "devices":nearby.keys.sorted(by: { $0.uuidString < $1.uuidString }).map {
             ["id":$0.uuidString,"name":names[$0] ?? "Máy in"] }]
    }

    func scan(includeComputers: Bool = false) async throws {
        if central == nil { central = CBCentralManager(delegate:self,queue:.main) }
        for _ in 0..<80 where central.state == .unknown || central.state == .resetting {
            try await Task.sleep(nanoseconds:100_000_000)
        }
        guard central.state == .poweredOn else {
            throw Notice(central.state == .unauthorized ? "Cho phép Bluetooth trong Cài đặt của iPhone." : "Bật Bluetooth trên iPhone rồi tìm lại.")
        }
        guard !ready else { return }
        failure = nil
        nearby.removeAll()
        names.removeAll()
        virtualOnly.removeAll()
        self.includeComputers = includeComputers
        scanning = true
        central.scanForPeripherals(withServices:nil,options:nil)
        changed?()
    }
    func stop() {
        if scanning { central?.stopScan(); scanning = false; changed?() }
    }
    func disconnect() {
        stop()
        let old = device
        write = nil
        device = nil
        resumeWrite(error:Notice("Đã ngắt kết nối máy in."))
        if let old { central?.cancelPeripheralConnection(old) }
        changed?()
    }

    func connect(_ id: String) async throws {
        guard let uuid = UUID(uuidString:id), let next = nearby[uuid], !ready else {
            throw Notice("Hãy tìm và chọn lại máy in.")
        }
        disconnect()
        device = next
        next.delegate = self
        failure = nil
        choices = []
        central.connect(next,options:nil)
        for _ in 0..<120 {
            if ready { return }
            if failure != nil { break }
            try await Task.sleep(nanoseconds:100_000_000)
        }
        disconnect()
        throw Notice(failure ?? "Không kết nối được máy in. Hãy đóng các app khác đang dùng máy in và thử lại.")
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn {
            device = nil
            write = nil
            scanning = false
            failure = "Bluetooth đã tắt hoặc chưa được cấp quyền."
            resumeWrite(error:Notice("Bluetooth đã tắt hoặc chưa được cấp quyền."))
            changed?()
        }
    }
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String:Any], rssi RSSI: NSNumber) {
        guard scanning, advertisementData[CBAdvertisementDataIsConnectable] as? Bool != false else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? ""
        let isVirtual = Self.isVirtual(advertisementData)
        let likelyPrinter = ["318","flash","label","printer","print","xprinter","4bar","jl-","gprinter","bt-pr","a3-"].contains(where:name.lowercased().contains)
        guard isVirtual || (includeComputers && !name.isEmpty) || likelyPrinter else { return }
        if isVirtual || !likelyPrinter || includeComputers { virtualOnly.insert(peripheral.identifier) }
        names[peripheral.identifier] = Self.hasService(Self.fastService,in:advertisementData) ? "Máy in ảo A7 · Nhanh" : isVirtual ? "Máy in ảo A7" : name
        nearby[peripheral.identifier] = peripheral
        changed?()
    }
    static func isVirtual(_ ad: [String:Any]) -> Bool {
        hasService(virtualService,in:ad) || hasService(fastService,in:ad)
    }
    private static func hasService(_ service: CBUUID, in ad: [String:Any]) -> Bool {
        let ids = (ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []) +
                  (ad[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? [])
        return ids.contains(service) || (ad[CBAdvertisementDataServiceDataKey] as? [CBUUID:Data])?[service] != nil
    }
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === device else { return }
        peripheral.discoverServices(virtualOnly.contains(peripheral.identifier) ? [Self.virtualService,Self.fastService] : nil)
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if peripheral === device { failure = "Không kết nối được máy in đã chọn." }
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === device else { return }
        device = nil
        write = nil
        failure = "Mất kết nối máy in. Hãy kiểm tra tem trước khi in lại."
        resumeWrite(error:Notice("Mất kết nối máy in. Hãy kiểm tra tem trước khi in lại."))
        changed?()
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === device else { return }
        let virtual = virtualOnly.contains(peripheral.identifier)
        let services = (peripheral.services ?? []).filter {
            virtual ? [Self.virtualService,Self.fastService].contains($0.uuid) : !["1800","1801","180A","180F","FE59"].contains($0.uuid.uuidString)
        }
        pending = services.count
        if services.isEmpty { failure = virtual ? "Chưa tìm thấy máy in ảo A7 trên thiết bị này." : "Máy không cung cấp dịch vụ in Bluetooth LE. Hãy dùng PDF." }
        for service in services { peripheral.discoverCharacteristics(nil,for:service) }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === device else { return }
        for c in service.characteristics ?? [] where c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse) {
            if !c.uuid.uuidString.hasPrefix("8EC900") { choices.append(c) }
        }
        pending -= 1
        guard pending == 0 else { return }
        if let input = choices.first(where: { $0.uuid == Self.fastInput && $0.service?.uuid == Self.fastService && $0.properties.contains(.write) }) {
            names[peripheral.identifier] = "Máy in ảo A7 · Nhanh"
            write = input
            changed?()
            return
        }
        if let input = choices.first(where: { $0.uuid == Self.virtualInput && $0.service?.uuid == Self.virtualService }) {
            names[peripheral.identifier] = "Máy in ảo A7"
            write = input
            changed?()
            return
        }
        if virtualOnly.contains(peripheral.identifier) {
            failure = "Thiết bị không có kênh in ảo A7."
            return
        }
        let priority = ["FF02","FFF2","FFE1","AE01","2AF1","FF01","FFF1","6E400002-B5A3-F393-E0A9-E50E24DCCA9E","49535343-8841-43F4-A8D4-ECBE34729BB3"]
        for id in priority {
            if let c = choices.first(where:{ $0.uuid.uuidString == id }) { write = c; break }
        }
        if write == nil && choices.count == 1 { write = choices.first }
        if write == nil { failure = "Không xác định được kênh in Bluetooth LE. Hãy chọn Chia sẻ PDF." }
        changed?()
    }
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === device, characteristic === write else { return }
        guard waiter?.0 == .acknowledgement else { return }
        resumeWrite(error:error == nil ? nil : Notice("Máy in không nhận đủ tem. Kiểm tra giấy và kết nối."))
    }
    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guard peripheral === device, waiter?.0 == .capacity else { return }
        resumeWrite()
    }
    private func resumeWrite(error: Error? = nil) {
        guard let pending = waiter else { return }
        waiter = nil
        timer?.cancel()
        timer = nil
        if let error { pending.1.resume(throwing:error) }
        else { pending.1.resume() }
    }
    private func waitFor(_ event: WriteEvent, start: () -> Void = {}) async throws {
        try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<Void,Error>) in
            waiter = (event,continuation)
            timer = Task { @MainActor [weak self] in
                do { try await Task.sleep(nanoseconds:10_000_000_000) } catch { return }
                self?.resumeWrite(error:Notice("Máy in phản hồi quá chậm. Kiểm tra tem trước khi in lại."))
            }
            start()
        }
    }

    func send(_ data: Data) async throws {
        guard ready, let p = device, let c = write else { throw Notice("Chưa kết nối máy in.") }
        let stream = c.properties.contains(.writeWithoutResponse)
        let limit = p.maximumWriteValueLength(for:.withoutResponse)
        let chunk = min(512,limit,stream && !fast ? limit : p.maximumWriteValueLength(for:.withResponse))
        guard chunk > 0 else { throw Notice("Kênh Bluetooth không cho phép gửi dữ liệu.") }
        let packets = fast ? try PreviewPackets.frames(data,mtu:chunk) : nil
        let count = packets?.count ?? (data.count + chunk - 1)/chunk
        failure = nil
        do {
            for i in 0..<count {
                let offset = i*chunk
                let packet = packets?[i] ?? data.subdata(in:offset..<min(data.count,offset+chunk))
                let confirm = !stream || (packets != nil && i == count-1)
                while stream && !p.canSendWriteWithoutResponse {
                    guard ready, p === device else { throw Notice("Mất kết nối máy in.") }
                    try await waitFor(.capacity)
                }
                guard ready, p === device else { throw Notice("Mất kết nối máy in.") }
                if confirm {
                    try await waitFor(.acknowledgement) {
                        p.writeValue(packet,for:c,type:.withResponse)
                    }
                } else {
                    p.writeValue(packet,for:c,type:.withoutResponse)
                }
            }
            guard ready, p === device else { throw Notice("Kết nối bị ngắt. Kiểm tra tem trước khi in lại.") }
        } catch {
            disconnect()
            throw error
        }
    }

}
