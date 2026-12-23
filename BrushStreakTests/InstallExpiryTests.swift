import Foundation
import XCTest
#if canImport(BrushStreakCore)
@testable import BrushStreakCore
#else
@testable import BrushStreak
#endif

final class InstallExpiryTests: XCTestCase {
    private func profile(_ expiry: String) -> Data {
        // Signature bytes around a property list, like a real profile. They are not valid text.
        Data([0x30, 0x82, 0xFF, 0x00, 0xFE]) + Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>CreationDate</key><date>2026-12-23T21:10:00Z</date>
        <key>ExpirationDate</key><date>\(expiry)</date>
        <key>TimeToLive</key><integer>7</integer>
        </dict></plist>
        """.utf8) + Data([0xA0, 0x82, 0xFF, 0xD8])
    }

    func testReadsTheEndDateFromASignedProfile() {
        XCTAssertEqual(InstallExpiry.date(inProfile: profile("2026-12-30T21:10:00Z")), at("2026-12-30 16:10"))
    }

    func testUnreadableProfilesGiveNoDate() {
        XCTAssertNil(InstallExpiry.date(inProfile: Data()))
        XCTAssertNil(InstallExpiry.date(inProfile: Data("</plist><?xml".utf8)))
        XCTAssertNil(InstallExpiry.date(inProfile: profile("soon")))
        XCTAssertNil(InstallExpiry.ofThisApp, "tests run without a signing profile")
    }

    func testWarnsTheDayBeforeAndAtTheEnd() {
        let expiry = at("2026-12-30 16:10")
        XCTAssertEqual(InstallExpiry.notices(for: expiry, now: at("2026-12-23 16:10")).map(\.date), [at("2026-12-29 16:10"), expiry])
        XCTAssertEqual(InstallExpiry.notices(for: expiry, now: at("2026-12-30 09:00")).map(\.id), ["renew.now"])
        XCTAssertEqual(InstallExpiry.notices(for: expiry, now: at("2026-12-30 16:10")), [])
    }
}
