import Foundation

/// When the installed copy stops opening. Apple's signing profile for a free account lasts 7 days.
enum InstallExpiry {
    struct Notice: Equatable {
        var id: String
        var date: Date
        var title: String
        var body: String
    }

    /// Nil where nothing runs out, such as in the simulator.
    static var ofThisApp: Date? {
        guard let file = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: file) else { return nil }
        return date(inProfile: data)
    }

    /// A profile is a signed container with a readable property list in the middle.
    static func date(inProfile data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8))?.lowerBound,
              let end = data.range(of: Data("</plist>".utf8), in: start..<data.endIndex)?.upperBound,
              let list = try? PropertyListSerialization.propertyList(from: Data(data[start..<end]), format: nil) as? [String: Any]
        else { return nil }
        return list["ExpirationDate"] as? Date
    }

    /// One notification the day before and one at the end. Renewing early is no use: Xcode keeps
    /// using the old profile until it runs out.
    static func notices(for expiry: Date, now: Date) -> [Notice] {
        let steps = "connect this iPhone to your Mac and press Run in Xcode. Your history stays."
        return [
            Notice(id: "renew.soon", date: expiry.addingTimeInterval(-86_400),
                   title: "BrushStreak stops opening tomorrow", body: "Once it does, " + steps),
            Notice(id: "renew.now", date: expiry,
                   title: "Time to renew BrushStreak", body: "To keep using it, " + steps),
        ].filter { $0.date > now }
    }
}
