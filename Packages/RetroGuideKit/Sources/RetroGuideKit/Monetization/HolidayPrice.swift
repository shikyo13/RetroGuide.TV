import Foundation

/// RetroGuide Pro's holiday price, which the App Store ends with the year 2026.
/// The app mentions it only while it lasts; the amount comes from the App Store.
public enum HolidayPrice {
    /// The first day without it, in the viewer's own time zone.
    private static let end = DateComponents(year: 2027, month: 1, day: 1)

    public static func isOn(at date: Date, timeZone: TimeZone = .current) -> Bool {
        // The day is a Gregorian one, whichever calendar the device uses.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let end = calendar.date(from: end) else { return false }
        return date < end
    }
}
