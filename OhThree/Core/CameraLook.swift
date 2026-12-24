import Foundation

/// One of the ten cameras. All the numbers that make its picture live here, so a look can be
/// tuned without touching the code that draws it.
struct CameraLook: Identifiable, Hashable, Sendable {
    enum ID: String, CaseIterable, Codable, Sendable {
        case pocket, flash, flip, silver, night, beach, tape, web, mono, cool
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
    static let all: [CameraLook] = [
        .init(id: .pocket, name: "Pocket 03", isFree: true, backdrop: .init(0x0A35EE), ink: .init(0xFFFFFF),
              recipe: .init(red: 0.96, green: 1.0, blue: 1.08, exposure: 1.08, contrast: 1.18, saturation: 1.22,
                            blackPoint: 6, bloom: 0.28, grain: 2.2, colorNoise: 3, longEdge: 900,
                            jpegQuality: 0.52, sharpness: 1.5)),
        .init(id: .flash, name: "Party Flash", isFree: true, backdrop: .init(0xDE0650), ink: .init(0xFFFFFF),
              recipe: .init(red: 1.0, green: 1.0, blue: 1.06, exposure: 1.0, contrast: 1.38, saturation: 1.12,
                            blackPoint: 14, bloom: 0.42, grain: 3, colorNoise: 4, longEdge: 900,
                            jpegQuality: 0.55, sharpness: 1.4, flashFalloff: true)),
        .init(id: .flip, name: "Flip Phone", isFree: true, backdrop: .init(0xFF5A14), ink: .init(0x2A0A00),
              recipe: .init(red: 1.03, green: 1.03, blue: 0.9, exposure: 1.05, contrast: 0.92, saturation: 0.8,
                            blackPoint: -16, bloom: 0.5, grain: 2, colorNoise: 2, longEdge: 330,
                            jpegQuality: 0.3, sharpness: 1.4)),
        .init(id: .silver, name: "Silver 07", isFree: false, backdrop: .init(0xB9BFCA), ink: .init(0x14161C),
              recipe: .init(red: 1.08, green: 1.0, blue: 0.93, exposure: 1.12, contrast: 1.1, saturation: 1.12,
                            blackPoint: 2, bloom: 0.25, grain: 3, colorNoise: 4, longEdge: 1024,
                            jpegQuality: 0.75, sharpness: 1.2)),
        .init(id: .night, name: "Night Mode", isFree: false, backdrop: .init(0x101A3D), ink: .init(0xFFFFFF),
              recipe: .init(red: 1.12, green: 0.98, blue: 0.82, exposure: 0.92, contrast: 1.3, saturation: 1.25,
                            blackPoint: 6, bloom: 0.6, grain: 7, colorNoise: 9, longEdge: 760,
                            jpegQuality: 0.45, sharpness: 0.9)),
        .init(id: .beach, name: "Summer 01", isFree: false, backdrop: .init(0xFFB300), ink: .init(0x2B1A00),
              recipe: .init(red: 1.0, green: 1.03, blue: 1.05, exposure: 1.24, contrast: 1.05, saturation: 1.05,
                            blackPoint: -6, bloom: 0.6, grain: 2, colorNoise: 3, longEdge: 800,
                            jpegQuality: 0.55, sharpness: 1.5)),
        .init(id: .tape, name: "Tape Cam", isFree: false, backdrop: .init(0x3A3F4A), ink: .init(0xFFFFFF),
              recipe: .init(red: 1.0, green: 0.97, blue: 1.1, exposure: 1.0, contrast: 0.95, saturation: 1.15,
                            blackPoint: -18, bloom: 0.45, grain: 3, colorNoise: 4, longEdge: 520,
                            jpegQuality: 0.5, sharpness: 1.2, tape: true)),
        .init(id: .web, name: "Webcam 99", isFree: false, backdrop: .init(0x5A1FF0), ink: .init(0xFFFFFF),
              recipe: .init(red: 0.92, green: 1.06, blue: 1.0, exposure: 1.1, contrast: 1.12, saturation: 0.7,
                            blackPoint: -8, bloom: 0.3, grain: 2, colorNoise: 3, longEdge: 230,
                            jpegQuality: 0.24, sharpness: 1.2)),
        .init(id: .mono, name: "Mono 02", isFree: false, backdrop: .init(0x17181C), ink: .init(0xFFFFFF),
              recipe: .init(exposure: 1.05, contrast: 1.35, saturation: 0, blackPoint: 8, bloom: 0.3, grain: 6,
                            colorNoise: 0, longEdge: 860, jpegQuality: 0.6, sharpness: 1.7)),
        .init(id: .cool, name: "Cool Blue", isFree: false, backdrop: .init(0x00B3CF), ink: .init(0x00222A),
              recipe: .init(red: 0.84, green: 0.98, blue: 1.22, exposure: 1.04, contrast: 1.15, saturation: 1.0,
                            blackPoint: 0, bloom: 0.4, grain: 2.5, colorNoise: 3.5, longEdge: 900,
                            jpegQuality: 0.55, sharpness: 1.7)),
    ]

    static func look(_ id: ID) -> CameraLook { all.first { $0.id == id } ?? all[0] }

    /// The camera `steps` away in the row, going round at the ends.
    static func neighbour(of id: ID, steps: Int) -> CameraLook {
        let here = all.firstIndex { $0.id == id } ?? 0
        let count = all.count
        return all[((here + steps) % count + count) % count]
    }
}
