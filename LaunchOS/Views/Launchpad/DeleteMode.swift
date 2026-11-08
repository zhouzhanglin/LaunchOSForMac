import SwiftUI

/// 删除模式下的轻微抖动，类似系统主屏幕的编辑态。
/// 每个图标有固定的随机相位与幅度，避免整页同步摆动。
private struct WobbleEffect: ViewModifier {
    let active: Bool
    @State private var shaking = false
    @State private var delay = Double.random(in: 0...0.12)
    @State private var amplitude = Double.random(in: 0.8...1.8)

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(shaking ? amplitude : -amplitude))
            .offset(x: shaking ? 0.7 : -0.7, y: shaking ? -0.4 : 0.4)
            .animation(
                shaking
                    ? .linear(duration: 0.11).repeatForever(autoreverses: true).delay(delay)
                    : .easeOut(duration: 0.15),
                value: shaking
            )
            .onAppear { shaking = active }
            .onChange(of: active) { _, newValue in shaking = newValue }
    }
}

extension View {
    func deleteModeWobble(_ active: Bool) -> some View {
        modifier(WobbleEffect(active: active))
    }
}

/// 图标右上角的删除按钮，点击后走统一的二次确认流程。
/// 删除按钮尺寸与贴角位移都随图标边长计算，大小屏与文件夹内保持一致的比例。
enum DeleteBadgeMetrics {
    static func size(for iconSide: CGFloat) -> CGFloat {
        max(18, min(iconSide * 0.24, 26))
    }

    static func outset(for iconSide: CGFloat) -> CGFloat {
        size(for: iconSide) * 0.45
    }
}

struct DeleteBadge: View {
    @EnvironmentObject private var store: AppStore
    let app: AppItem
    var size: CGFloat = 22

    var body: some View {
        Button {
            store.requestTrash(app.id)
        } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: size, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.red)
                .shadow(color: .black.opacity(0.55), radius: 3, x: 0, y: 1)
        }
        .buttonStyle(.plain)
        .help("移到废纸篓")
    }
}

extension AppActions {
    static func isDeletable(_ app: AppItem, preferences: Preferences) -> Bool {
        canMoveToTrash(app, customDirectories: preferences.customDirectories)
    }
}
