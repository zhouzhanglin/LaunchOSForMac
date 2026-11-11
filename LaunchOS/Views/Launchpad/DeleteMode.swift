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

/// 删除角标的尺寸与贴角规则，随图标边长计算，大小屏与文件夹内保持一致比例。
enum DeleteBadgeMetrics {
    static func size(for iconSide: CGFloat) -> CGFloat {
        max(18, min(iconSide * 0.24, 26))
    }

    /// 按钮相对图标左上角的贴角位移：按钮左上角与图标左上角基本重合，
    /// 圆心因此压在角点上，与经典启动台的角标位置一致。
    static func outset(for iconSide: CGFloat) -> CGFloat {
        size(for: iconSide) * 0.25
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
            // 与经典启动台一致：白色圆底 + 深色叉号。
            ZStack {
                Circle()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.35), radius: 3, x: 0, y: 1)
                Image(systemName: "xmark")
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.78))
            }
            .frame(width: size, height: size)
            // 命中区域就是圆形本身，不额外扩大。
            .contentShape(Circle())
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
