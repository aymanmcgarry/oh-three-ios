import Foundation

/// Where the app points people outside itself.
enum AppInfo {
    static let termsURL = URL(string: "https://jobcatcherapp.com/terms")!
    static let privacyURL = URL(string: "https://jobcatcherapp.com/privacy/oh-three")!
    static let helpURL = URL(string: "https://jobcatcherapp.com/support/oh-three")!
    /// Apple's own page with everything a person subscribes to.
    static let plansURL = URL(string: "https://apps.apple.com/account/subscriptions")!
    static let feedbackURL = URL(string: "mailto:inquiries@jobcatcherapp.com?subject=Oh%20Three%20feedback")!
}
