import Foundation

/// The orange date in the corner: today's day and month, with a year the person picks.
enum DateStamp {
    static let years = Array(1998...2009)
    static let defaultYear = 2003

    static func text(for date: Date, year: Int, calendar: Calendar = .init(identifier: .gregorian)) -> String {
        let parts = calendar.dateComponents([.month, .day], from: date)
        return String(format: "'%02d %02d %02d", year % 100, parts.month ?? 1, parts.day ?? 1)
    }
}
