import Foundation
import IOKit.hid

/// The Apple lid sensor exposes a high-resolution feature report on newer firmware.
actor LidAngleSensor {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private var device: IOHIDDevice?
    private var reportID: CFIndex = 7

    init() {
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: 0x05AC,
            kIOHIDPrimaryUsagePageKey: 0x20,
            kIOHIDPrimaryUsageKey: 0x8A,
        ] as CFDictionary)
    }

    func read() -> Double? {
        if let device {
            if let angle = readReport(reportID, from: device) { return angle }
            disconnect()
            return nil
        }

        let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> ?? []
        for candidate in devices {
            guard IOHIDDeviceOpen(candidate, 0) == kIOReturnSuccess else { continue }
            for id: CFIndex in [7, 1] {
                guard let angle = readReport(id, from: candidate) else { continue }
                device = candidate
                reportID = id
                return angle
            }
            IOHIDDeviceClose(candidate, 0)
        }
        return nil
    }

    func disconnect() {
        if let device {
            IOHIDDeviceClose(device, 0)
            self.device = nil
        }
    }

    private func readReport(_ id: CFIndex, from device: IOHIDDevice) -> Double? {
        var bytes = [UInt8](repeating: 0, count: 8)
        var count = bytes.count
        let result = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, id, &bytes, &count)
        guard result == kIOReturnSuccess else { return nil }
        return Self.decode(bytes.prefix(count), id: id)
    }

    nonisolated static func decode(_ report: ArraySlice<UInt8>, id: CFIndex) -> Double? {
        guard id == 7 || id == 1 else { return nil }
        let payloadSize = id == 7 ? 4 : 2
        guard report.first == UInt8(id), report.count >= payloadSize + 1 else { return nil }
        let value = report.dropFirst().prefix(payloadSize).enumerated().reduce(UInt32(0)) { result, byte in
            result | (UInt32(byte.element) << (byte.offset * 8))
        }
        let degrees = Double(value) / (id == 7 ? 100 : 1)
        return degrees <= 180 ? degrees : nil
    }
}
