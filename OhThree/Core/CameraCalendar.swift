import Foundation

/// A calendar month. New cameras arrive on the 1st, at midnight wherever the phone is.
struct Month: Hashable, Comparable, Sendable {
    let year: Int, month: Int

    init(_ year: Int, _ month: Int) { self.year = year; self.month = month }

    init(of date: Date, in zone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month], from: date)
        self.init(parts.year ?? 2027, parts.month ?? 1)
    }

    func adding(_ months: Int) -> Month {
        let count = year * 12 + month - 1 + months
        return Month(count / 12, count % 12 + 1)
    }

    /// "March". The app is in English, so this is too.
    var name: String {
        ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"][month - 1]
    }

    static func < (a: Month, b: Month) -> Bool { (a.year, a.month) < (b.year, b.month) }
}

/// Which cameras are out on a given day. All of them ship inside the app, so nothing is fetched and the list never lies.
struct CameraCalendar {
    /// The month the first extra camera comes out. Set this to the launch month before the first submission.
    static let first = Month(2027, 1)

    let today: Month
    init(today: Date = .now) { self.today = Month(of: today) }

    static func month(of look: CameraLook) -> Month? {
        CameraLook.monthly.firstIndex(of: look).map { first.adding($0) }
    }

    /// The cameras in the row today: the first ten, then the ones added since.
    var shelf: [CameraLook] { CameraLook.firstTen + added }
    var added: [CameraLook] { CameraLook.monthly.filter { Self.month(of: $0)! <= today } }
    var coming: [CameraLook] { CameraLook.monthly.filter { Self.month(of: $0)! > today } }
    var newThisMonth: CameraLook? { added.last { Self.month(of: $0) == today } }

    func isOut(_ look: CameraLook) -> Bool { shelf.contains(look) }
}
