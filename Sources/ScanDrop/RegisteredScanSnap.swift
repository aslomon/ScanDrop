import Foundation

struct RegisteredScanSnap: Sendable {
    let model: String
    let firmware: String?

    static func load() -> [Self] {
        guard let key = CFStringCreateWithCString(nil, "Devices", CFStringBuiltInEncodings.UTF8.rawValue),
            let domain = CFStringCreateWithCString(
                nil, "com.fujitsu.pfu.ScanSnapHomeSetting", CFStringBuiltInEncodings.UTF8.rawValue
            ),
            let devices = CFPreferencesCopyAppValue(key, domain) as? NSArray
        else { return [] }

        var registrations: [String: Self] = [:]
        for index in 0..<min(devices.count, 128) {
            guard let device = devices[index] as? NSDictionary,
                let name = device["DeviceName"] as? String,
                let model = ScanSnapCatalog.model(in: name)
            else { continue }
            if registrations[model]?.firmware == nil {
                let firmware = validatedFirmware(device["FirmwareVersion"] as? String)
                registrations[model] = Self(model: model, firmware: firmware)
            }
        }
        return registrations.values.sorted { $0.model < $1.model }
    }

    private static func validatedFirmware(_ value: String?) -> String? {
        guard let value else { return nil }
        let bytes = value.utf8.prefix(5)
        guard bytes.count == 4,
            bytes.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) }),
            bytes.contains(where: { (48...57).contains($0) })
        else { return nil }
        return value
    }
}
