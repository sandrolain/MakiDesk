import AppKit
import CoreBluetooth
import Observation
import SwiftUI

@main
enum MakiDeskBLEMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = BLEAppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class BLEAppDelegate: NSObject, NSApplicationDelegate {
    private var windowController: BLEWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        if let iconURL = Bundle.main.url(forResource: "Bluetooth", withExtension: "png"),
           let icon = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = icon
        }
        let controller = BLEWindowController()
        windowController = controller
        controller.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController?.show()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu(title: "MakiDesk BLE")
        appMenu.addItem(withTitle: "About MakiDesk BLE",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                        keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide MakiDesk BLE",
                        action: #selector(NSApplication.hide(_:)),
                        keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others",
                                         action: #selector(NSApplication.hideOtherApplications(_:)),
                                         keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All",
                        action: #selector(NSApplication.unhideAllApplications(_:)),
                        keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit MakiDesk BLE",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        appItem.submenu = appMenu

        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "Close Window",
                         action: #selector(NSWindow.performClose(_:)),
                         keyEquivalent: "w")
        fileItem.submenu = fileMenu

        // Standard Edit menu, so ⌘C, ⌘V, ⌘X, ⌘A and ⌘Z work in text and selectable values.
        // BLE does not depend on MakiShared, so the menu is written out here.
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize",
                           action: #selector(NSWindow.performMiniaturize(_:)),
                           keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom",
                           action: #selector(NSWindow.performZoom(_:)),
                           keyEquivalent: "")
        let grow = NSMenuItem(title: "Increase Window Size",
                              action: #selector(increaseWindowSize(_:)),
                              keyEquivalent: "=")
        grow.keyEquivalentModifierMask = [.command, .option]
        grow.target = self
        windowMenu.addItem(grow)
        let shrink = NSMenuItem(title: "Decrease Window Size",
                                action: #selector(decreaseWindowSize(_:)),
                                keyEquivalent: "-")
        shrink.keyEquivalentModifierMask = [.command, .option]
        shrink.target = self
        windowMenu.addItem(shrink)
        windowMenu.addItem(withTitle: "Enter Full Screen",
                           action: #selector(NSWindow.toggleFullScreen(_:)),
                           keyEquivalent: "f")
        windowMenu.items.last?.keyEquivalentModifierMask = [.command, .control]
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front",
                           action: #selector(NSApplication.arrangeInFront(_:)),
                           keyEquivalent: "")
        NSApp.windowsMenu = windowMenu
        windowItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
        return mainMenu
    }

    @objc private func increaseWindowSize(_ sender: Any?) {
        windowController?.resizeWindow(by: 1)
    }

    @objc private func decreaseWindowSize(_ sender: Any?) {
        windowController?.resizeWindow(by: -1)
    }
}

@MainActor
private final class BLEWindowController: NSWindowController {
    private let store = BLEScannerStore()

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 660),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.collectionBehavior = [.fullScreenPrimary]
        window.title = "MakiDesk BLE"
        window.minSize = NSSize(width: 760, height: 500)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        // Center first; a saved frame from an earlier run then replaces it.
        window.center()
        window.setFrameAutosaveName("MakiDeskBLE")
        window.contentView = NSHostingView(rootView: BLERootView(store: store))
    }

    required init?(coder: NSCoder) { nil }

    func show() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func resizeWindow(by direction: CGFloat) {
        guard let window else { return }
        let frame = window.frame
        let visibleFrame = window.screen?.visibleFrame ?? frame
        let proposedWidth = frame.width + direction * 80
        let proposedHeight = frame.height + direction * 60
        let width = min(max(proposedWidth, window.minSize.width), visibleFrame.width)
        let height = min(max(proposedHeight, window.minSize.height), visibleFrame.height)
        let newFrame = NSRect(x: frame.midX - width / 2,
                              y: frame.midY - height / 2,
                              width: width,
                              height: height)
        window.setFrame(newFrame, display: true, animate: true)
    }
}

@MainActor
@Observable
// CoreBluetooth delegates are delivered on the main queue set on the central
// manager below; this keeps every callback on the store's UI actor.
final class BLEScannerStore: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    enum Phase: Equatable {
        case unavailable(String)
        case idle
        case scanning
        case connecting
        case discovering
        case connected
    }

    struct Device: Identifiable, Equatable {
        let id: UUID
        var name: String
        var rssi: Int
        var isConnectable: Bool
        var advertisedServices: [CBUUID] = []
        var discoveredServices: [CBUUID] = []
        var manufacturerIdentifier: UInt16?

        var displayedServices: [CBUUID] {
            var seen = Set<String>()
            return (advertisedServices + discoveredServices).filter { seen.insert($0.uuidString).inserted }
        }

        var manufacturerName: String? {
            manufacturerIdentifier.flatMap(BLEAssignedNumbers.companyName)
        }

        var manufacturerLabel: String? {
            guard let manufacturerIdentifier else { return nil }
            let company = manufacturerName ?? "Company ID"
            return "\(company) · 0x\(String(format: "%04X", manufacturerIdentifier))"
        }

        var inferredType: String? {
            BLEAssignedNumbers.deviceType(advertisedServices: displayedServices)
        }
    }

    struct Characteristic: Identifiable {
        var id: CBUUID { uuid }
        let uuid: CBUUID
        let properties: CBCharacteristicProperties
        var displayedValue: String?
        var isReading = false
        var readError: String?

        var standardName: String? { BLEAssignedNumbers.characteristicName(uuid) }
        var symbol: String { BLEAssignedNumbers.characteristicSymbol(uuid) }
    }

    struct Service: Identifiable {
        var id: CBUUID { uuid }
        let uuid: CBUUID
        var characteristics: [Characteristic] = []

        var standardName: String? { BLEAssignedNumbers.serviceName(uuid) }
        var symbol: String { BLEAssignedNumbers.serviceSymbol(uuid) }
    }

    private struct ServiceCacheEntry {
        let services: [Service]
        let capturedAt: Date
    }

    private enum Operation {
        case discover
        case read(serviceUUID: CBUUID, characteristicUUID: CBUUID)
    }

    private(set) var phase: Phase = .idle
    private(set) var devices: [Device] = []
    private(set) var services: [Service] = []
    private(set) var selectedID: UUID?
    private(set) var cachedServiceTimestamp: Date?
    private(set) var scanSecondsRemaining = 0
    private(set) var detailMessage = "Select a device, then explicitly request service discovery."

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripherals: [UUID: CBPeripheral] = [:]
    @ObservationIgnored private var selectedPeripheralID: UUID?
    @ObservationIgnored private var pendingCharacteristicServices = 0
    @ObservationIgnored private var operation: Operation?
    @ObservationIgnored private var pendingReadRequested = false
    @ObservationIgnored private var pendingReadCharacteristic: CBCharacteristic?
    @ObservationIgnored private var scanTimeout: Task<Void, Never>?
    @ObservationIgnored private var scanDeadline: Date?
    @ObservationIgnored private var serviceCache: [UUID: ServiceCacheEntry] = [:]

    override init() {
        super.init()
        guard let usageDescription = Bundle.main.object(
            forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription"
        ) as? String, !usageDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            phase = .unavailable(
                "This BLE app bundle is missing its Bluetooth privacy description. Rebuild MakiDesk and reopen BLE Scanner."
            )
            return
        }
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func select(_ id: UUID) {
        guard selectedID != id else { return }
        if selectedPeripheralID != nil {
            disconnectConnection(updateMessage: false, stopScanning: false)
        }
        let wasScanning = phase == .scanning
        selectedID = id
        if !wasScanning { phase = .idle }
        let name = devices.first(where: { $0.id == id })?.name ?? "device"
        if let entry = serviceCache[id] {
            services = entry.services
            cachedServiceTimestamp = entry.capturedAt
            detailMessage = entry.services.isEmpty
                ? "No services were reported during the previous discovery for “\(name)”."
                : "Showing cached service data for “\(name)”."
        } else {
            services = []
            cachedServiceTimestamp = nil
            detailMessage = "Select “\(name)” and request service discovery."
        }
    }

    func startScan() {
        guard phase != .connecting, phase != .discovering, phase != .connected else { return }
        guard let central else { return }
        guard central.state == .poweredOn else {
            phase = .unavailable(Self.stateDescription(central.state))
            return
        }
        scanTimeout?.cancel()
        scanDeadline = Date().addingTimeInterval(25)
        scanSecondsRemaining = 25
        devices.removeAll()
        peripherals.removeAll()
        selectedID = nil
        services.removeAll()
        cachedServiceTimestamp = nil
        detailMessage = "Select a device, then explicitly request service discovery."
        phase = .scanning
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        scanTimeout = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.phase == .scanning,
                      let deadline = self.scanDeadline else { return }
                self.scanSecondsRemaining = max(0, Int(ceil(deadline.timeIntervalSinceNow)))
                if self.scanSecondsRemaining == 0 {
                    self.stopScan()
                    return
                }
            }
        }
    }

    func stopScan() {
        // Sort once when the scan ends. Sorting on every new device made the list jump under the pointer.
        devices.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        scanTimeout?.cancel()
        scanTimeout = nil
        scanDeadline = nil
        scanSecondsRemaining = 0
        central?.stopScan()
        if phase == .scanning { phase = .idle }
    }

    func discoverSelectedServices() {
        guard let central, let id = selectedID, let peripheral = peripherals[id] else { return }
        guard central.state == .poweredOn else {
            detailMessage = Self.stateDescription(central.state)
            return
        }
        selectedPeripheralID = id
        operation = .discover
        peripheral.delegate = self
        if phase == .connected {
            detailMessage = "Discovering services…"
            phase = .discovering
            peripheral.discoverServices(nil)
        } else {
            detailMessage = "Connecting to \(deviceName(id))…"
            phase = .connecting
            central.connect(peripheral)
        }
    }

    func readValue(serviceUUID: CBUUID, characteristicUUID: CBUUID) {
        guard phase != .connecting, phase != .discovering,
              let central, let id = selectedID, let peripheral = peripherals[id],
              let characteristic = services.first(where: { $0.uuid == serviceUUID })?
                .characteristics.first(where: { $0.uuid == characteristicUUID }),
              characteristic.properties.contains(.read) else { return }
        guard central.state == .poweredOn else {
            detailMessage = Self.stateDescription(central.state)
            return
        }
        updateCharacteristic(serviceUUID: serviceUUID, characteristicUUID: characteristicUUID) {
            $0.isReading = true
            $0.readError = nil
        }
        selectedPeripheralID = id
        operation = .read(serviceUUID: serviceUUID, characteristicUUID: characteristicUUID)
        pendingReadRequested = false
        pendingReadCharacteristic = nil
        peripheral.delegate = self
        // The CoreBluetooth object comes from the peripheral: the store keeps only
        // its own model of each characteristic.
        let cbCharacteristic = peripheral.services?
            .first(where: { $0.uuid == serviceUUID })?
            .characteristics?
            .first(where: { $0.uuid == characteristicUUID })
        if phase == .connected, let cbCharacteristic {
            // Services were discovered on this connection already, so the
            // characteristic can be read directly instead of rediscovering all of them.
            detailMessage = "Reading the selected characteristic…"
            peripheral.readValue(for: cbCharacteristic)
        } else if phase == .connected {
            detailMessage = "Discovering services to read the selected characteristic…"
            phase = .discovering
            peripheral.discoverServices(nil)
        } else {
            detailMessage = "Connecting to \(deviceName(id)) to read the selected characteristic…"
            phase = .connecting
            central.connect(peripheral)
        }
    }

    func disconnectSelectedDevice() {
        disconnectConnection(updateMessage: true, stopScanning: true)
    }

    private func disconnectConnection(updateMessage: Bool, stopScanning: Bool) {
        if stopScanning { stopScan() }
        scanTimeout?.cancel()
        if let id = selectedPeripheralID, let peripheral = peripherals[id] {
            failPendingRead("The read was cancelled because the connection closed.")
            central?.cancelPeripheralConnection(peripheral)
            if updateMessage { detailMessage = "Disconnected from \(deviceName(id))." }
        }
        selectedPeripheralID = nil
        operation = nil
        pendingReadRequested = false
        pendingReadCharacteristic = nil
        if case .unavailable = phase { return }
        phase = .idle
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if case .unavailable = phase { phase = .idle }
        default:
            stopScan()
            if let id = selectedPeripheralID, let peripheral = peripherals[id] {
                failPendingRead(Self.stateDescription(central.state))
                central.cancelPeripheralConnection(peripheral)
            }
            selectedPeripheralID = nil
            operation = nil
            pendingReadRequested = false
            pendingReadCharacteristic = nil
            phase = .unavailable(Self.stateDescription(central.state))
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let id = peripheral.identifier
        peripherals[id] = peripheral
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advertisedName ?? peripheral.name ?? "Unnamed device"
        let isConnectable = advertisementData[CBAdvertisementDataIsConnectable] as? Bool ?? true
        let advertisedServices = Self.advertisedServices(in: advertisementData)
        let manufacturerIdentifier = (advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data)
            .flatMap(BLEAssignedNumbers.companyIdentifier(in:))
        if let index = devices.firstIndex(where: { $0.id == id }) {
            devices[index].name = name
            devices[index].rssi = RSSI.intValue
            devices[index].isConnectable = isConnectable
            if !advertisedServices.isEmpty { devices[index].advertisedServices = advertisedServices }
            if let manufacturerIdentifier { devices[index].manufacturerIdentifier = manufacturerIdentifier }
        } else {
            let cached = serviceCache[id]?.services.map(\.uuid) ?? []
            devices.append(Device(id: id,
                                  name: name,
                                  rssi: RSSI.intValue,
                                  isConnectable: isConnectable,
                                  advertisedServices: advertisedServices,
                                  discoveredServices: cached,
                                  manufacturerIdentifier: manufacturerIdentifier))
            if selectedID == nil { select(id) }
        }
        if selectedID == id, serviceCache[id] != nil { select(id) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral.identifier == selectedPeripheralID else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        phase = .discovering
        detailMessage = "Discovering services…"
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        guard peripheral.identifier == selectedPeripheralID else { return }
        failPendingRead(error?.localizedDescription ?? "The device did not allow the connection.")
        operation = nil
        pendingReadRequested = false
        pendingReadCharacteristic = nil
        phase = .idle
        detailMessage = error?.localizedDescription ?? "Could not connect to this device."
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral.identifier == selectedPeripheralID else { return }
        if let error {
            detailMessage = "Service discovery failed: \(error.localizedDescription)"
            failPendingRead(error.localizedDescription)
            finishOperation()
            return
        }
        let found = peripheral.services ?? []
        // Keep values from the last explicit read while rebuilding fresh
        // service metadata after reconnecting to the peripheral.
        let previousServices = serviceCache[peripheral.identifier]?.services ?? services
        services = found.map { discoveredService in
            var restored = Service(uuid: discoveredService.uuid)
            restored.characteristics = previousServices
                .first(where: { $0.uuid == discoveredService.uuid })?.characteristics ?? []
            return restored
        }
        guard !found.isEmpty else {
            detailMessage = "No services were reported by this device."
            failPendingRead("The selected service was not found on the device.")
            cacheServices(for: peripheral.identifier)
            finishOperation()
            return
        }
        pendingCharacteristicServices = found.count
        for service in found { peripheral.discoverCharacteristics(nil, for: service) }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        guard peripheral.identifier == selectedPeripheralID else { return }
        if let index = services.firstIndex(where: { $0.uuid == service.uuid }) {
            let previousCharacteristics = services[index].characteristics
            services[index].characteristics = (service.characteristics ?? []).map { discovered in
                let previous = previousCharacteristics.first(where: { $0.uuid == discovered.uuid })
                return Characteristic(uuid: discovered.uuid, properties: discovered.properties,
                               displayedValue: previous?.displayedValue,
                               isReading: previous?.isReading ?? false,
                               readError: previous?.readError)
            }
            if let error { detailMessage = "Some characteristic metadata could not be discovered: \(error.localizedDescription)" }
            if case let .read(serviceUUID, characteristicUUID) = operation,
               pendingReadCharacteristic == nil,
               service.uuid == serviceUUID,
               let target = service.characteristics?.first(where: { $0.uuid == characteristicUUID }),
               target.properties.contains(.read) {
                pendingReadCharacteristic = target
            }
        }
        pendingCharacteristicServices = max(0, pendingCharacteristicServices - 1)
        if pendingCharacteristicServices == 0 {
            if case .discover = operation {
                if detailMessage == "Discovering services…" {
                    detailMessage = "Found \(services.count) service(s). Characteristic values are not read."
                }
                cacheServices(for: peripheral.identifier)
                finishOperation()
            } else if case .read = operation, !pendingReadRequested {
                if let target = pendingReadCharacteristic {
                    detailMessage = "Reading \(target.uuid.uuidString)…"
                    pendingReadRequested = true
                    peripheral.readValue(for: target)
                } else {
                    failPendingRead("The selected readable characteristic was not found on the device.")
                    finishOperation()
                }
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard peripheral.identifier == selectedPeripheralID,
              case let .read(serviceUUID, characteristicUUID) = operation,
              characteristic.service?.uuid == serviceUUID,
              characteristic.uuid == characteristicUUID else { return }
        if let error {
            failPendingRead(error.localizedDescription)
            detailMessage = "Could not read characteristic: \(error.localizedDescription)"
        } else if let data = characteristic.value {
            let hex = data.map { String(format: "%02X", $0) }.joined(separator: " ")
            let textValue = String(data: data, encoding: .utf8)
                .flatMap { $0.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) } ? $0 : nil }
            let rendered = textValue.map { "HEX: \(hex)\nText: \($0)" } ?? "HEX: \(hex)"
            updateCharacteristic(serviceUUID: serviceUUID, characteristicUUID: characteristicUUID) {
                $0.displayedValue = rendered
                $0.isReading = false
                $0.readError = nil
            }
            updateCachedServices(for: peripheral.identifier)
            detailMessage = "Characteristic value read successfully."
        } else {
            failPendingRead("The device returned no value.")
        }
        finishOperation()
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        guard peripheral.identifier == selectedPeripheralID else { return }
        failPendingRead(error?.localizedDescription ?? "The device disconnected before the operation completed.")
        selectedPeripheralID = nil
        if case .unavailable = phase { return }
        phase = .idle
        operation = nil
        pendingReadRequested = false
        pendingReadCharacteristic = nil
        if let error {
            detailMessage = "Connection ended: \(error.localizedDescription)"
        } else {
            detailMessage = "The device disconnected."
        }
    }

    private func finishOperation() {
        operation = nil
        pendingReadRequested = false
        pendingReadCharacteristic = nil
        phase = .connected
    }

    private func updateCharacteristic(serviceUUID: CBUUID,
                                      characteristicUUID: CBUUID,
                                      _ update: (inout Characteristic) -> Void) {
        guard let serviceIndex = services.firstIndex(where: { $0.uuid == serviceUUID }),
              let characteristicIndex = services[serviceIndex].characteristics.firstIndex(where: { $0.uuid == characteristicUUID }) else { return }
        update(&services[serviceIndex].characteristics[characteristicIndex])
    }

    private func updateCachedServices(for id: UUID) {
        guard let entry = serviceCache[id] else { return }
        serviceCache[id] = ServiceCacheEntry(services: services, capturedAt: entry.capturedAt)
    }

    private func failPendingRead(_ message: String) {
        guard case let .read(serviceUUID, characteristicUUID) = operation else { return }
        updateCharacteristic(serviceUUID: serviceUUID, characteristicUUID: characteristicUUID) {
            $0.isReading = false
            $0.readError = message
        }
    }

    private func deviceName(_ id: UUID) -> String {
        devices.first(where: { $0.id == id })?.name ?? "device"
    }

    private func cacheServices(for id: UUID) {
        let now = Date()
        serviceCache[id] = ServiceCacheEntry(services: services, capturedAt: now)
        if selectedID == id {
            cachedServiceTimestamp = now
            detailMessage += " Cached in memory until BLE Scanner closes."
        }
        if let index = devices.firstIndex(where: { $0.id == id }) {
            devices[index].discoveredServices = services.map(\.uuid)
        }
    }

    private static func advertisedServices(in data: [String: Any]) -> [CBUUID] {
        let keys = [
            CBAdvertisementDataServiceUUIDsKey,
            CBAdvertisementDataOverflowServiceUUIDsKey,
            CBAdvertisementDataSolicitedServiceUUIDsKey,
        ]
        var seen = Set<String>()
        return keys
            .compactMap { data[$0] as? [CBUUID] }
            .flatMap { $0 }
            .filter { seen.insert($0.uuidString).inserted }
    }

    private static func stateDescription(_ state: CBManagerState) -> String {
        switch state {
        case .poweredOn: "Bluetooth is ready."
        case .poweredOff: "Bluetooth is off. Turn it on in System Settings."
        case .unauthorized: "Bluetooth access is not authorized. Review Privacy & Security settings."
        case .unsupported: "This Mac does not support Bluetooth Low Energy."
        case .resetting: "Bluetooth is resetting. Try again shortly."
        case .unknown: "Waiting for Bluetooth to become available."
        @unknown default: "Bluetooth is unavailable."
        }
    }
}

private struct BLERootView: View {
    @Bindable var store: BLEScannerStore

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text("Nearby devices").font(.headline)
                    Spacer()
                    Button {
                        if store.phase == .scanning { store.stopScan() } else { store.startScan() }
                    } label: {
                        Label(store.phase == .scanning
                              ? "Stop · \(store.scanSecondsRemaining)s"
                              : "Scan",
                              systemImage: store.phase == .scanning ? "stop.fill" : "dot.radiowaves.left.and.right")
                    }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(store.phase == .connecting || store.phase == .discovering || store.phase == .connected)
                }
                .padding()
                List(selection: Binding(get: { store.selectedID }, set: { newValue in
                    if let id = newValue { store.select(id) }
                })) {
                    ForEach(store.devices) { device in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(device.name).lineLimit(1)
                                Spacer()
                                Text("\(device.rssi) dBm").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            HStack {
                                Text(device.id.uuidString)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                if !device.isConnectable {
                                    Text("Not connectable")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            HStack(spacing: 8) {
                                if let type = device.inferredType {
                                    Label("Possible type: \(type)", systemImage: "tag")
                                }
                                if let manufacturer = device.manufacturerLabel {
                                    Label(manufacturer, systemImage: "building.2")
                                }
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            if !device.displayedServices.isEmpty {
                                HStack(spacing: 6) {
                                    ForEach(device.displayedServices.prefix(5), id: \.uuidString) { serviceUUID in
                                        Image(systemName: BLEAssignedNumbers.serviceSymbol(serviceUUID))
                                            .foregroundStyle(.secondary)
                                            .help(BLEAssignedNumbers.serviceName(serviceUUID)
                                                  ?? "Service \(serviceUUID.uuidString)")
                                    }
                                    let remaining = device.displayedServices.count - 5
                                    if remaining > 0 { Text("+\(remaining)").font(.caption2) }
                                }
                            }
                        }
                        .tag(device.id)
                        .padding(.vertical, 3)
                    }
                }
                .overlay {
                    if store.devices.isEmpty {
                        ContentUnavailableView(store.phase == .scanning ? "Scanning…" : "No devices yet",
                                               systemImage: "dot.radiowaves.left.and.right",
                                               description: Text("Start a scan to find nearby BLE devices."))
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 480)
        } detail: {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.devices.first(where: { $0.id == store.selectedID })?.name ?? "Device details")
                            .font(.title2.weight(.semibold))
                        if let selectedID = store.selectedID {
                            Text(selectedID.uuidString).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                    Spacer()
                    if store.phase == .connected {
                        Button("Disconnect", systemImage: "xmark.circle") {
                            store.disconnectSelectedDevice()
                        }
                    }
                    // Short labels keep the header inside the 760 pt minimum window;
                    // the full description is in the tooltip.
                    Button(store.cachedServiceTimestamp == nil ? "Discover" : "Refresh") {
                        store.discoverSelectedServices()
                    }
                        .help(store.cachedServiceTimestamp == nil
                              ? "Discover services and characteristics"
                              : "Refresh services and characteristics")
                        .disabled(store.selectedID == nil
                                  || store.devices.first(where: { $0.id == store.selectedID })?.isConnectable == false
                                  || store.phase == .scanning
                                  || store.phase == .connecting
                                  || store.phase == .discovering)
                }
                Text(store.phaseText).font(.caption).foregroundStyle(.secondary)
                Text(store.detailMessage).font(.callout).foregroundStyle(.secondary)
                if let cachedAt = store.cachedServiceTimestamp {
                    Label("Cached in memory · \(cachedAt.formatted(date: .numeric, time: .shortened))",
                          systemImage: "clock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if store.services.isEmpty {
                    ContentUnavailableView(
                        store.cachedServiceTimestamp == nil ? "No service data" : "No GATT services found",
                        systemImage: "list.bullet.rectangle",
                        description: Text(store.cachedServiceTimestamp == nil
                                          ? "Service discovery runs only after you press the button above."
                                          : "The last explicit discovery found no services. You can refresh it above."))
                    Spacer()
                } else {
                    List {
                        ForEach(store.services) { service in
                            Section {
                                if service.characteristics.isEmpty {
                                    Text("No characteristics reported").foregroundStyle(.secondary)
                                }
                                ForEach(service.characteristics) { characteristic in
                                    HStack(alignment: .top, spacing: 10) {
                                        Image(systemName: characteristic.symbol)
                                            .frame(width: 18)
                                            .foregroundStyle(.secondary)
                                            .help(characteristic.standardName.map { "\($0) · \(characteristic.uuid.uuidString)" }
                                                  ?? "Characteristic \(characteristic.uuid.uuidString)")
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(characteristic.standardName ?? "Unmapped characteristic")
                                                .font(.body)
                                            Text(characteristic.uuid.uuidString)
                                                .font(.caption.monospaced())
                                                .textSelection(.enabled)
                                            Text(characteristic.properties.labels.joined(separator: " · "))
                                                .font(.caption).foregroundStyle(.secondary)
                                            if let value = characteristic.displayedValue {
                                                Text(value)
                                                    .font(.caption.monospaced())
                                                    .textSelection(.enabled)
                                            }
                                            if let readError = characteristic.readError {
                                                Text(readError)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer(minLength: 8)
                                        if characteristic.isReading {
                                            ProgressView().controlSize(.small)
                                        } else if characteristic.properties.contains(.read) {
                                            Button {
                                                store.readValue(serviceUUID: service.uuid,
                                                                characteristicUUID: characteristic.uuid)
                                            } label: {
                                                Label("Read", systemImage: "arrow.down.to.line")
                                            }
                                            .help("Read this characteristic value from the device")
                                            .disabled(store.phase == .connecting || store.phase == .discovering)
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            } header: {
                                HStack(spacing: 8) {
                                    Image(systemName: service.symbol)
                                        .help(service.standardName.map { "\($0) · \(service.uuid.uuidString)" }
                                              ?? "Service \(service.uuid.uuidString)")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(service.standardName ?? "Unmapped service")
                                            .font(.headline)
                                        Text(service.uuid.uuidString)
                                            .font(.caption.monospaced())
                                            .textSelection(.enabled)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
        .frame(minWidth: 760, minHeight: 500)
    }
}

private extension BLEScannerStore.Phase {
    var description: String {
        switch self {
        case let .unavailable(message): message
        case .idle: "Ready"
        case .scanning: "Scanning nearby devices…"
        case .connecting: "Connecting to selected device…"
        case .discovering: "Discovering services and characteristics…"
        case .connected: "Connected"
        }
    }
}

private extension BLEScannerStore {
    var phaseText: String { phase.description }
}

private extension CBCharacteristicProperties {
    var labels: [String] {
        var values: [String] = []
        if contains(.read) { values.append("Read") }
        if contains(.write) { values.append("Write") }
        if contains(.writeWithoutResponse) { values.append("Write without response") }
        if contains(.notify) { values.append("Notify") }
        if contains(.indicate) { values.append("Indicate") }
        if contains(.broadcast) { values.append("Broadcast") }
        if contains(.authenticatedSignedWrites) { values.append("Signed writes") }
        if contains(.extendedProperties) { values.append("Extended properties") }
        return values.isEmpty ? ["No reported properties"] : values
    }
}
