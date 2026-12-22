import Foundation
import Testing
@testable import RetroGuideKit

struct HolidayPriceTests {
    @Test(arguments: ["America/Chicago", "Asia/Tokyo", "Pacific/Honolulu"])
    func lastsThroughDecember31WhereTheViewerIs(zone: String) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let lastMinute = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 59)))
        let newYear = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)))

        #expect(HolidayPrice.isOn(at: lastMinute, timeZone: timeZone))
        #expect(!HolidayPrice.isOn(at: newYear, timeZone: timeZone))
    }
}
