import CoreBluetooth

/// Human-readable names and lightweight classification for common Bluetooth
/// SIG Assigned Numbers, verified against the 2026-11-21 document.
/// Source: https://www.bluetooth.com/specifications/assigned-numbers/
enum BLEAssignedNumbers {
    private static let serviceNames: [UInt16: String] = [
        0x1800: "Generic Access",
        0x1801: "Generic Attribute",
        0x1802: "Immediate Alert",
        0x1803: "Link Loss",
        0x1804: "Tx Power",
        0x1805: "Current Time",
        0x1806: "Reference Time Update",
        0x1807: "Next DST Change",
        0x1808: "Glucose",
        0x1809: "Health Thermometer",
        0x180A: "Device Information",
        0x180D: "Heart Rate",
        0x180E: "Phone Alert Status",
        0x180F: "Battery",
        0x1810: "Blood Pressure",
        0x1811: "Alert Notification",
        0x1812: "Human Interface Device",
        0x1813: "Scan Parameters",
        0x1814: "Running Speed and Cadence",
        0x1815: "Automation IO",
        0x1816: "Cycling Speed and Cadence",
        0x1818: "Cycling Power",
        0x1819: "Location and Navigation",
        0x181A: "Environmental Sensing",
        0x181B: "Body Composition",
        0x181C: "User Data",
        0x181D: "Weight Scale",
        0x181E: "Bond Management",
        0x181F: "Continuous Glucose Monitoring",
        0x1820: "Internet Protocol Support",
        0x1821: "Indoor Positioning",
        0x1822: "Pulse Oximeter",
        0x1823: "HTTP Proxy",
        0x1824: "Transport Discovery",
        0x1825: "Object Transfer",
        0x1826: "Fitness Machine",
        0x1827: "Mesh Provisioning",
        0x1828: "Mesh Proxy",
        0x1829: "Reconnection Configuration",
        0x183A: "Insulin Delivery",
        0x183B: "Binary Sensor",
        0x183C: "Emergency Configuration",
        0x183D: "Authorization Control",
        0x183E: "Physical Activity Monitor",
        0x183F: "Elapsed Time",
        0x1840: "Generic Health Sensor",
        0x1843: "Audio Input Control",
        0x1844: "Volume Control",
        0x1845: "Volume Offset Control",
        0x1846: "Coordinated Set Identification",
        0x1847: "Device Time",
        0x1848: "Media Control",
        0x1849: "Generic Media Control",
        0x184A: "Constant Tone Extension",
        0x184B: "Telephone Bearer",
        0x184C: "Generic Telephone Bearer",
        0x184D: "Microphone Control",
        0x184E: "Audio Stream Control",
        0x184F: "Broadcast Audio Scan",
        0x1850: "Published Audio Capabilities",
        0x1851: "Basic Audio Announcement",
        0x1852: "Broadcast Audio Announcement",
        0x1853: "Common Audio",
        0x1854: "Hearing Access",
        0x1855: "Telephony and Media Audio",
        0x1856: "Public Broadcast Announcement",
        0x1857: "Electronic Shelf Label",
        0x1858: "Gaming Audio",
        0x1859: "Mesh Proxy Solicitation",
        0x185A: "Industrial Measurement Device",
        0x185B: "Ranging",
        0x185C: "HID ISO",
        0x185D: "Cookware",
        0x185E: "Voice Assistant",
        0x185F: "Generic Voice Assistant",
        0x1860: "Tire Pressure Monitoring System",
    ]

    private static let characteristicNames: [UInt16: String] = [
        0x2A00: "Device Name",
        0x2A01: "Appearance",
        0x2A02: "Peripheral Privacy Flag",
        0x2A03: "Reconnection Address",
        0x2A04: "Peripheral Preferred Connection Parameters",
        0x2A05: "Service Changed",
        0x2A06: "Alert Level",
        0x2A07: "Tx Power Level",
        0x2A08: "Date Time",
        0x2A09: "Day of Week",
        0x2A0A: "Day Date Time",
        0x2A0C: "Exact Time 256",
        0x2A0D: "DST Offset",
        0x2A0E: "Time Zone",
        0x2A0F: "Local Time Information",
        0x2A11: "Time with DST",
        0x2A12: "Time Accuracy",
        0x2A13: "Time Source",
        0x2A14: "Reference Time Information",
        0x2A16: "Time Update Control Point",
        0x2A17: "Time Update State",
        0x2A18: "Glucose Measurement",
        0x2A19: "Battery Level",
        0x2A1C: "Temperature Measurement",
        0x2A1D: "Temperature Type",
        0x2A1E: "Intermediate Temperature",
        0x2A21: "Measurement Interval",
        0x2A23: "System ID",
        0x2A24: "Model Number String",
        0x2A25: "Serial Number String",
        0x2A26: "Firmware Revision String",
        0x2A27: "Hardware Revision String",
        0x2A28: "Software Revision String",
        0x2A29: "Manufacturer Name String",
        0x2A2A: "Regulatory Certification Data List",
        0x2A2B: "Current Time",
        0x2A31: "Scan Refresh",
        0x2A37: "Heart Rate Measurement",
        0x2A38: "Body Sensor Location",
        0x2A39: "Heart Rate Control Point",
        0x2A3F: "Alert Status",
        0x2A49: "Blood Pressure Feature",
        0x2A4A: "HID Information",
        0x2A4B: "Report Map",
        0x2A4C: "HID Control Point",
        0x2A4D: "Report",
        0x2A4E: "Protocol Mode",
        0x2A50: "PnP ID",
        0x2A53: "RSC Measurement",
        0x2A5B: "CSC Measurement",
        0x2A5C: "CSC Feature",
        0x2A5D: "Sensor Location",
        0x2A6E: "Temperature",
        0x2A6F: "Humidity",
        0x2A70: "True Wind Speed",
        0x2A71: "True Wind Direction",
        0x2A72: "Apparent Wind Speed",
        0x2A73: "Apparent Wind Direction",
        0x2A74: "Gust Factor",
        0x2A76: "UV Index",
        0x2A77: "Irradiance",
        0x2A78: "Rainfall",
        0x2A7D: "Descriptor Value Changed",
        0x2A7E: "Aerobic Heart Rate Lower Limit",
        0x2A7F: "Aerobic Threshold",
        0x2A80: "Age",
        0x2A81: "Anaerobic Heart Rate Lower Limit",
        0x2A82: "Anaerobic Heart Rate Upper Limit",
        0x2A83: "Anaerobic Threshold",
        0x2A84: "Aerobic Heart Rate Upper Limit",
        0x2A85: "Date of Birth",
        0x2A86: "Date of Threshold Assessment",
        0x2A87: "Email Address",
        0x2A88: "Fat Burn Heart Rate Lower Limit",
        0x2A89: "Fat Burn Heart Rate Upper Limit",
        0x2A8A: "First Name",
        0x2A8B: "Five Zone Heart Rate Limits",
        0x2A8C: "Gender",
        0x2A8D: "Heart Rate Max",
        0x2A8E: "Height",
        0x2A8F: "Hip Circumference",
        0x2A90: "Last Name",
        0x2A91: "Maximum Recommended Heart Rate",
        0x2A92: "Resting Heart Rate",
        0x2A93: "Sport Type for Aerobic and Anaerobic Thresholds",
        0x2A94: "Three Zone Heart Rate Limits",
        0x2A95: "Two Zone Heart Rate Limit",
        0x2A96: "VO2 Max",
        0x2A97: "Waist Circumference",
        0x2A98: "Weight",
        0x2A99: "Database Change Increment",
        0x2A9A: "User Index",
        0x2A9D: "Weight Measurement",
        0x2A9E: "Weight Scale Feature",
        0x2AA6: "Central Address Resolution",
        0x2AAE: "Available Audio Contexts",
        0x2AAF: "Supported Audio Contexts",
        0x2B29: "Client Supported Features",
        0x2B2A: "Database Hash",
    ]

    /// Common company identifiers. Unknown IDs remain visible as hexadecimal
    /// values, because the advertisement does not prove a retail brand/model.
    private static let companyNames: [UInt16: String] = [
        0x0001: "Nokia Mobile Phones",
        0x0006: "Microsoft",
        0x004C: "Apple, Inc.",
        0x0059: "Nordic Semiconductor ASA",
        0x0065: "HP, Inc.",
        0x0067: "GN Hearing",
        0x006B: "Polar Electro OY",
        0x0075: "Samsung Electronics Co. Ltd.",
        0x0087: "Garmin International, Inc.",
        0x0089: "GN Hearing A/S",
        0x00E0: "Google",
        0x018E: "Google LLC",
        0x02F2: "GoPro, Inc.",
        0x0CC2: "Anker Innovations Limited",
        0x0CCB: "NOTHING TECHNOLOGY LIMITED",
    ]

    static func shortAssignedNumber(for uuid: CBUUID) -> UInt16? {
        let value = uuid.uuidString.uppercased()
        if value.count == 4 { return UInt16(value, radix: 16) }
        let suffix = "-0000-1000-8000-00805F9B34FB"
        guard value.hasSuffix(suffix),
              let first32 = UInt32(value.dropLast(suffix.count), radix: 16),
              first32 <= UInt32(UInt16.max) else { return nil }
        return UInt16(first32)
    }

    static func serviceName(_ uuid: CBUUID) -> String? {
        shortAssignedNumber(for: uuid).flatMap { serviceNames[$0] }
    }

    static func characteristicName(_ uuid: CBUUID) -> String? {
        shortAssignedNumber(for: uuid).flatMap { characteristicNames[$0] }
    }

    static func companyName(_ identifier: UInt16) -> String? {
        companyNames[identifier]
    }

    static func companyIdentifier(in manufacturerData: Data) -> UInt16? {
        guard manufacturerData.count >= 2 else { return nil }
        return UInt16(manufacturerData[manufacturerData.startIndex])
            | (UInt16(manufacturerData[manufacturerData.startIndex + 1]) << 8)
    }

    static func deviceType(advertisedServices: [CBUUID]) -> String? {
        let numbers = Set(advertisedServices.compactMap(shortAssignedNumber(for:)))
        if !numbers.isDisjoint(with: [0x1843, 0x1844, 0x1845, 0x1848, 0x1849])
            || numbers.contains(where: { (UInt16(0x184E)...UInt16(0x1858)).contains($0) }) {
            return "Audio device"
        }
        if !numbers.isDisjoint(with: [0x1854, 0x1855]) { return "Hearing device" }
        if !numbers.isDisjoint(with: [0x1812, 0x185C]) { return "HID input device" }
        if !numbers.isDisjoint(with: [0x180D, 0x1808, 0x1809, 0x1810, 0x181B, 0x181D, 0x181F, 0x1822, 0x183A, 0x1840]) {
            return "Health or fitness sensor"
        }
        if !numbers.isDisjoint(with: [0x1814, 0x1816, 0x1818, 0x1826, 0x183E]) { return "Fitness device" }
        if !numbers.isDisjoint(with: [0x1815, 0x181A, 0x1821, 0x183B, 0x185A, 0x185B, 0x1860]) {
            return "Sensor or smart-home device"
        }
        if !numbers.isDisjoint(with: [0x180F]) { return "Battery-reporting BLE accessory" }
        return nil
    }

    static func serviceSymbol(_ uuid: CBUUID) -> String {
        guard let number = shortAssignedNumber(for: uuid) else { return "dot.radiowaves.left.and.right" }
        switch number {
        case 0x180D, 0x1808, 0x1809, 0x1810, 0x181B, 0x181D, 0x181F, 0x1822, 0x183A, 0x1840:
            return "heart.text.square"
        case 0x180F:
            return "battery.100percent"
        case 0x1812, 0x185C:
            return "keyboard"
        case 0x1814, 0x1816, 0x1818, 0x1826, 0x183E:
            return "figure.run"
        case 0x1815, 0x181A, 0x1821, 0x183B, 0x185A, 0x185B, 0x1860:
            return "sensor"
        case 0x1843...0x1858:
            return "waveform"
        case 0x180A:
            return "info.circle"
        default:
            return "dot.radiowaves.left.and.right"
        }
    }

    static func characteristicSymbol(_ uuid: CBUUID) -> String {
        guard let number = shortAssignedNumber(for: uuid) else { return "character" }
        switch number {
        case 0x2A19: return "battery.100percent"
        case 0x2A37, 0x2A18, 0x2A35, 0x2A5B, 0x2A53, 0x2A1C, 0x2A6E, 0x2A6F:
            return "waveform.path.ecg"
        case 0x2A24, 0x2A25, 0x2A26, 0x2A27, 0x2A28, 0x2A29, 0x2A50:
            return "tag"
        case 0x2A4B, 0x2A4D, 0x2A4E:
            return "keyboard"
        case 0x2A00, 0x2A01:
            return "info.circle"
        default:
            return "character"
        }
    }
}
