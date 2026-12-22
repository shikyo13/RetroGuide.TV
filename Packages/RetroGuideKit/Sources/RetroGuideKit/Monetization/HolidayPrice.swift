import Foundation

/// RetroGuide Pro's holiday price, which the App Store ends with the year 2026.
/// The app mentions it only while it lasts; the amount comes from the App Store.
public enum HolidayPrice {
    /// The first day without it, in the viewer's own time zone.
    private static let lastDayEnds = DateComponents(year: 2027, month: 1, day: 1)
    /// When the first App Store changes its price. The others follow over the
    /// next hours, some of them while it's still December 31 there: 11 PM in New
    /// York, 8 PM in Los Angeles.
    private static let firstStoreChanges = DateComponents(timeZone: .gmt, year: 2026, month: 12, day: 31, hour: 15)

    /// Whether every App Store still has the holiday price, so what it charges
    /// now is worth remembering as `known`.
    public static func isEverywhere(at date: Date) -> Bool {
        guard let change = Calendar(identifier: .gregorian).date(from: firstStoreChanges) else { return false }
        return date < change
    }

    /// Whether `price` is the holiday price: through December 31 where the viewer
    /// is, and once stores begin to change, only while it's the `known` one.
    public static func isOn(at date: Date, timeZone: TimeZone = .current, price: String, known: String?) -> Bool {
        // The day is a Gregorian one, whichever calendar the device uses.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let end = calendar.date(from: lastDayEnds), date < end else { return false }
        return isEverywhere(at: date) || price == known
    }
}
