import AppKit
import SwiftUI

struct WallpaperBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    let blurStrength: Double
    @State private var wallpaper: NSImage?

    var body: some View {
        ZStack {
            Color(white: colorScheme == .dark ? 0.06 : 0.82)
            if let wallpaper {
                Image(nsImage: wallpaper)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .scaleEffect(1.06)
                    .blur(radius: 3 + blurStrength * 26)
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.05, green: 0.09, blue: 0.22),
                        Color(red: 0.22, green: 0.10, blue: 0.32),
                        Color(red: 0.03, green: 0.20, blue: 0.34),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            LinearGradient(
                colors: [
                    Color.black.opacity(colorScheme == .dark ? 0.52 : 0.20),
                    Color.black.opacity(colorScheme == .dark ? 0.34 : 0.10),
                    Color.black.opacity(colorScheme == .dark ? 0.62 : 0.24),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .onAppear(perform: loadWallpaper)
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)) { _ in
            loadWallpaper()
        }
        .animation(.easeInOut(duration: 0.4), value: blurStrength)
    }

    private func loadWallpaper() {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let screen = NSScreen.main,
                  let url = NSWorkspace.shared.desktopImageURL(for: screen),
                  let image = NSImage(contentsOf: url) else { return }
            DispatchQueue.main.async { self.wallpaper = image }
        }
    }
}
