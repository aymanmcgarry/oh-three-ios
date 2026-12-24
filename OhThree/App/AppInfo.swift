import Foundation

/// Facts about the app that are filled in before it goes on the App Store.
enum AppInfo {
    static let name = "Oh Three"
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// The Contact row stays hidden until there is an address to write to.
    static let supportEmail: String? = nil
}
