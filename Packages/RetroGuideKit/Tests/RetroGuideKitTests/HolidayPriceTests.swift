import Foundation
import Testing
@testable import RetroGuideKit

struct HolidayPriceTests {
    private static let holiday = "$9.99"
    private static let regular = "$14.99"

    @Test("It lasts through December 31 where the viewer is", arguments: ["America/Chicago", "Asia/Tokyo", "Pacific/Honolulu"])
    func lastsThroughDecember31(zone: String) throws {
        let lastMinute = try date(2026, 12, 31, 23, 59, in: zone)
        let newYear = try date(2027, 1, 1, 0, 0, in: zone)

        #expect(try isOn(at: lastMinute, in: zone, price: Self.holiday))
        #expect(try !isOn(at: newYear, in: zone, price: Self.holiday))
    }

    @Test("A store that changed its price on December 31 ends it there", arguments: ["America/New_York", "America/Los_Angeles"])
    func endsWithTheStorePrice(zone: String) throws {
        let lastMinute = try date(2026, 12, 31, 23, 59, in: zone)

        #expect(try !isOn(at: lastMinute, in: zone, price: Self.regular))
    }

    @Test("Before any store changes, the price needs no comparison")
    func needsNoKnownPriceBeforeTheChange() throws {
        let zone = "America/Chicago"
        let morning = try date(2026, 12, 31, 8, 59, in: zone)
        let afterFirstChange = try date(2026, 12, 31, 9, 0, in: zone)

        #expect(HolidayPrice.isEverywhere(at: morning))
        #expect(try isOn(at: morning, in: zone, price: Self.holiday, known: nil))
        #expect(!HolidayPrice.isEverywhere(at: afterFirstChange))
        #expect(try !isOn(at: afterFirstChange, in: zone, price: Self.holiday, known: nil))
    }

    private func isOn(at date: Date, in zone: String, price: String, known: String? = holiday) throws -> Bool {
        HolidayPrice.isOn(at: date, timeZone: try #require(TimeZone(identifier: zone)), price: price, known: known)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, in zone: String) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }
}
