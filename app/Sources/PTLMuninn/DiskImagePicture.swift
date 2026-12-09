import AppKit
import SwiftUI

/// The picture behind the window of the disk image that people download: the app on the
/// left, Applications on the right, an arrow between them. `PTLMuninn --dmg-background
/// <folder>` draws it at both sizes; app/package.sh puts them in the disk image.
///
/// It is light on purpose: Finder writes the names under the icons in black over a picture,
/// even in dark mode. The sentence is in English only: the disk image has one picture.
@MainActor
enum DiskImagePicture {
    /// The window of the disk image, and where Finder puts the two icons (their centres).
    /// The Finder script of app/package.sh uses the same numbers.
    static let size = CGSize(width: 660, height: 400)
    static let appIcon = CGPoint(x: 170, y: 215)
    static let applications = CGPoint(x: 490, y: 215)

    static func render(into folder: String) {
        _ = NSApplication.shared
        let out = URL(fileURLWithPath: folder)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for (scale, name) in [(1.0, "dmg-background.png"), (2.0, "dmg-background@2x.png")] {
            let renderer = ImageRenderer(content: Picture().frame(width: size.width, height: size.height))
            renderer.scale = scale
            guard let image = renderer.cgImage,
                  let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { continue }
            try? data.write(to: out.appendingPathComponent(name))
            print(name)
        }
    }

    /// The PTL light palette, for this picture only.
    private static let ivory = Color(hex: 0xFFF8F1)
    private static let ink = Color(hex: 0x091E26)
    private static let terracotta = Color(hex: 0xBF3E21)
    private static let softTeal = Color(hex: 0xE5F2F1)
    private static let teal = Color(hex: 0x2E6B72)

    private struct Picture: View {
        var body: some View {
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [ivory, softTeal], startPoint: .top, endPoint: .bottom)

                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        RavenShape().fill(ink).frame(width: 38, height: 38)
                        Text("Drag PTL Muninn to Applications")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(ink)
                    }
                    Text("Then open it from your Applications folder.")
                        .font(.system(size: 13))
                        .foregroundStyle(teal)
                }
                .frame(width: size.width)
                .padding(.top, 34)

                // A box under each icon and its name, so they sit on something.
                ForEach([appIcon, applications], id: \.x) { centre in
                    RoundedRectangle(cornerRadius: 22)
                        .fill(Color.white.opacity(0.8))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(teal.opacity(0.2), lineWidth: 1))
                        .frame(width: 176, height: 206)
                        .position(x: centre.x, y: centre.y + 14)
                }

                Arrow()
                    .stroke(terracotta, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    .frame(width: 76, height: 30)
                    .position(x: (appIcon.x + applications.x) / 2, y: appIcon.y)
            }
            .frame(width: size.width, height: size.height)
        }
    }

    /// A straight arrow pointing right, drawn in its frame.
    private struct Arrow: Shape {
        func path(in rect: CGRect) -> Path {
            var p = Path()
            let y = rect.midY
            p.move(to: CGPoint(x: rect.minX, y: y))
            p.addLine(to: CGPoint(x: rect.maxX, y: y))
            p.move(to: CGPoint(x: rect.maxX - rect.height / 2, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: y))
            p.addLine(to: CGPoint(x: rect.maxX - rect.height / 2, y: rect.maxY))
            return p
        }
    }
}
