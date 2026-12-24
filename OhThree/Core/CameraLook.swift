import Foundation

/// One of the cameras. All the numbers that make its picture live here, so a look can be
/// tuned without touching the code that draws it.
struct CameraLook: Identifiable, Hashable, Sendable {
    enum ID: String, CaseIterable, Codable, Sendable {
        case pocket, flash, flip, silver, night, beach, tape, web, mono, cool
        case handheld, rose, keychain, sepia, scope, splash
    }

    /// 0...1 color, kept free of UIKit so this file can be tested on its own.
    struct RGB: Hashable, Sendable {
        var red, green, blue: Double
        init(_ hex: UInt32) {
            red = Double((hex >> 16) & 0xFF) / 255
            green = Double((hex >> 8) & 0xFF) / 255
            blue = Double(hex & 0xFF) / 255
        }
    }

    struct Inks: Hashable, Sendable {
        var dark, light: RGB
    }

    struct Recipe: Hashable, Sendable {
        /// Color cast, as a multiplier for each channel.
        var red = 1.0, green = 1.0, blue = 1.0
        var exposure = 1.0
        var contrast = 1.0
        var saturation = 1.0
        /// Points (of 255) taken off after contrast. Negative lifts the blacks.
        var blackPoint = 0.0
        /// How much blown-out light bleeds into its surroundings.
        var bloom = 0.0
        /// Standard deviation, in points of 255.
        var grain = 0.0
        var colorNoise = 0.0
        /// Long edge the picture is worked at. This is what makes it look like a small sensor.
        var longEdge = 900.0
        var jpegQuality = 0.5
        var sharpness = 1.0
        /// Bright middle, dark edges, like a tiny flash at a party.
        var flashFalloff = false
        /// Color fringes and scan lines.
        var tape = false
        /// How much darker the corners get, 0...1.
        var corners = 0.0
        /// Two inks: what black and white turn into.
        var inks: Inks?
        /// Only four shades, in big square dots.
        var fourShades = false
    }

    let id: ID
    let name: String
    let isFree: Bool
    let backdrop: RGB
    let ink: RGB
    let recipe: Recipe

    /// True when white text and controls sit on the backdrop.
    var usesLightInk: Bool { ink.red > 0.9 }

    static func == (a: CameraLook, b: CameraLook) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension CameraLook {
    static let all = firstTen + monthly

    static let firstTen: [CameraLook] = [
        .init(id: .pocket, name: "Pocket 03", isFree: true, backdrop: .init(0x0A35EE), ink: .init(0xFFFFFF),
              recipe: .init(red: 0.97, green: 1.0, blue: 1.06, exposure: 1.08, contrast: 1.12, saturation: 1.2, blackPoint: 0,
                            bloom: 0.16, grain: 1.2, colorNoise: 1, longEdge: 1400, jpegQuality: 0.7, sharpness: 0.9)),
        .init(id: .flash, name: "Party Flash", isFree: true, backdrop: .init(0xDE0650), ink: .init(0xFFFFFF),
              recipe: .init(red: 1.0, green: 1.0, blue: 1.05, exposure: 1.0, contrast: 1.24, saturation: 1.14, blackPoint: 5, bloom: 0.25,
                            grain: 1.6, colorNoise: 1.4, longEdge: 1400, jpegQuality: 0.7, sharpness: 0.9, flashFalloff: true)),
        .init(id: .flip, name: "Flip Phone", isFree: true, backdrop: .init(0xFF5A14), ink: .init(0x2A0A00),
              recipe: .init(red: 1.03, green: 1.03, blue: 0.92, exposure: 1.07, contrast: 1.0, saturation: 0.9, blackPoint: -10,
                            bloom: 0.35, grain: 1.2, colorNoise: 1, longEdge: 420, jpegQuality: 0.45, sharpness: 1.1)),
        .init(id: .silver, name: "Silver 07", isFree: false, backdrop: .init(0xB9BFCA), ink: .init(0x14161C),
              recipe: .init(red: 1.07, green: 1.0, blue: 0.94, exposure: 1.12, contrast: 1.08, saturation: 1.12, blackPoint: -2,
                            bloom: 0.16, grain: 1.2, colorNoise: 1, longEdge: 1600, jpegQuality: 0.8, sharpness: 0.8)),
        .init(id: .night, name: "Night Mode", isFree: false, backdrop: .init(0x101A3D), ink: .init(0xFFFFFF),
              recipe: .init(red: 1.12, green: 0.99, blue: 0.84, exposure: 1.04, contrast: 1.18, saturation: 1.22, blackPoint: 0,
                            bloom: 0.45, grain: 2.5, colorNoise: 2.5, longEdge: 1100, jpegQuality: 0.62, sharpness: 0.6)),
        .init(id: .beach, name: "Summer 01", isFree: false, backdrop: .init(0xFFB300), ink: .init(0x2B1A00),
              recipe: .init(red: 1.02, green: 1.03, blue: 1.03, exposure: 1.2, contrast: 1.04, saturation: 1.1, blackPoint: -5,
                            bloom: 0.35, grain: 1, colorNoise: 1, longEdge: 1300, jpegQuality: 0.72, sharpness: 0.9)),
        .init(id: .tape, name: "Tape Cam", isFree: false, backdrop: .init(0x3A3F4A), ink: .init(0xFFFFFF),
              recipe: .init(red: 1.0, green: 0.98, blue: 1.08, exposure: 1.05, contrast: 1.0, saturation: 1.18, blackPoint: -12, bloom: 0.35,
                            grain: 1.6, colorNoise: 2, longEdge: 620, jpegQuality: 0.6, sharpness: 1.0, tape: true)),
        .init(id: .web, name: "Webcam 99", isFree: false, backdrop: .init(0x5A1FF0), ink: .init(0xFFFFFF),
              recipe: .init(red: 0.93, green: 1.05, blue: 1.0, exposure: 1.12, contrast: 1.1, saturation: 0.78, blackPoint: -8,
                            bloom: 0.25, grain: 1.2, colorNoise: 1.5, longEdge: 300, jpegQuality: 0.38, sharpness: 1.0)),
        .init(id: .mono, name: "Mono 02", isFree: false, backdrop: .init(0x17181C), ink: .init(0xFFFFFF),
              recipe: .init(exposure: 1.1, contrast: 1.22, saturation: 0, blackPoint: 0, bloom: 0.2,
                            grain: 3, colorNoise: 0, longEdge: 1300, jpegQuality: 0.72, sharpness: 1.0)),
        .init(id: .cool, name: "Cool Blue", isFree: false, backdrop: .init(0x00B3CF), ink: .init(0x00222A),
              recipe: .init(red: 0.88, green: 0.99, blue: 1.18, exposure: 1.07, contrast: 1.1, saturation: 1.08, blackPoint: -3,
                            bloom: 0.25, grain: 1.4, colorNoise: 1.2, longEdge: 1400, jpegQuality: 0.7, sharpness: 1.0)),
    ]

    /// One comes out each month, in this order. `CameraCalendar` knows the dates.
    static let monthly: [CameraLook] = [
        .init(id: .handheld, name: "Handheld 98", isFree: false, backdrop: .init(0xB5C93A), ink: .init(0x1A2005),
              recipe: .init(exposure: 1.06, contrast: 1.25, saturation: 0, longEdge: 176, jpegQuality: 0.9, sharpness: 0.8,
                            inks: .init(dark: .init(0x24330F), light: .init(0xD6E37C)), fourShades: true)),
        .init(id: .rose, name: "Rose 05", isFree: false, backdrop: .init(0xFF9CC2), ink: .init(0x35051A),
              recipe: .init(red: 1.2, green: 0.9, blue: 1.04, exposure: 1.1, contrast: 0.98, saturation: 0.92, blackPoint: -16, bloom: 0.4,
                            grain: 1, colorNoise: 1, longEdge: 1400, jpegQuality: 0.74, sharpness: 0.8)),
        .init(id: .keychain, name: "Keychain 01", isFree: false, backdrop: .init(0x8E0F86), ink: .init(0xFFFFFF),
              recipe: .init(red: 1.08, green: 0.98, blue: 1.1, exposure: 1.06, contrast: 1.26, saturation: 1.42, blackPoint: 0, bloom: 0.25,
                            grain: 1.6, colorNoise: 2, longEdge: 480, jpegQuality: 0.42, sharpness: 1.2, corners: 0.18)),
        .init(id: .sepia, name: "Sepia 00", isFree: false, backdrop: .init(0x6E4220), ink: .init(0xFFFFFF),
              recipe: .init(exposure: 1.18, contrast: 1.34, saturation: 0, bloom: 0.25, grain: 2, longEdge: 1200, jpegQuality: 0.72, sharpness: 0.9,
                            inks: .init(dark: .init(0x210D03), light: .init(0xFFE7BC)))),
        .init(id: .scope, name: "Scope 02", isFree: false, backdrop: .init(0x0B5D3B), ink: .init(0xFFFFFF),
              recipe: .init(exposure: 1.18, contrast: 1.4, saturation: 0, bloom: 0.4, grain: 3, longEdge: 800, jpegQuality: 0.6, sharpness: 1.0,
                            corners: 0.25, inks: .init(dark: .init(0x03180C), light: .init(0xA2FF9C)))),
        .init(id: .splash, name: "Splash 04", isFree: false, backdrop: .init(0x7CCBFF), ink: .init(0x03203A),
              recipe: .init(red: 0.86, green: 1.05, blue: 1.1, exposure: 1.13, contrast: 1.04, saturation: 1.25, blackPoint: -6, bloom: 0.3,
                            grain: 1, colorNoise: 1, longEdge: 1300, jpegQuality: 0.72, sharpness: 0.9)),
    ]

    static func look(_ id: ID) -> CameraLook { all.first { $0.id == id } ?? all[0] }

    /// The camera `steps` away in the row, going round at the ends.
    static func neighbour(of id: ID, steps: Int, in row: [CameraLook]) -> CameraLook {
        let here = row.firstIndex { $0.id == id } ?? 0
        let count = row.count
        return row[((here + steps) % count + count) % count]
    }
}
