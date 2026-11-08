import AppKit

/// 运行时绘制 Dock 图标：深蓝紫玻璃底板 + 白色火箭与轨道，
/// 与系统自带图标拉开差异，同时保留「发射台」的语义。
enum AppIconFactory {
    static func apply() {
        NSApp.applicationIconImage = render(canvas: 512)
    }

    static func render(canvas: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: canvas, height: canvas), flipped: false) { rect in
            let scale = rect.width / 1024

            let outer = rect.insetBy(dx: 20 * scale, dy: 20 * scale)
            let background = NSBezierPath(
                roundedRect: outer,
                xRadius: 232 * scale,
                yRadius: 232 * scale
            )

            // 底板投影
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
            shadow.shadowBlurRadius = 46 * scale
            shadow.shadowOffset = NSSize(width: 0, height: -16 * scale)
            shadow.set()
            NSColor(calibratedRed: 0.06, green: 0.05, blue: 0.18, alpha: 1).setFill()
            background.fill()
            NSGraphicsContext.restoreGraphicsState()

            // 深蓝紫渐变
            NSGradient(colors: [
                NSColor(calibratedRed: 0.23, green: 0.51, blue: 0.96, alpha: 1),
                NSColor(calibratedRed: 0.42, green: 0.18, blue: 0.86, alpha: 1),
                NSColor(calibratedRed: 0.06, green: 0.05, blue: 0.18, alpha: 1),
            ])?.draw(in: background, angle: -62)

            // 顶部柔光
            NSGraphicsContext.saveGraphicsState()
            background.addClip()
            NSGradient(colors: [
                NSColor.white.withAlphaComponent(0.22),
                NSColor.clear,
            ])?.draw(
                from: NSPoint(x: rect.midX, y: rect.maxY - 60 * scale),
                to: NSPoint(x: rect.midX, y: rect.midY + 140 * scale),
                options: []
            )
            NSGraphicsContext.restoreGraphicsState()

            // 底部轨道弧线
            let orbit = NSBezierPath()
            orbit.appendArc(
                withCenter: NSPoint(x: rect.midX, y: rect.midY - 30 * scale),
                radius: 330 * scale,
                startAngle: 205,
                endAngle: 335
            )
            orbit.lineWidth = 16 * scale
            orbit.lineCapStyle = .round
            NSColor.white.withAlphaComponent(0.16).setStroke()
            orbit.stroke()

            // 火箭主体
            let configuration = NSImage.SymbolConfiguration(pointSize: 520 * scale, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor.white]))
            // macOS 27 的 SF Symbols 未提供 rocket，用纸飞机表达「发射」语义。
            let symbolName = NSImage(systemSymbolName: "paperplane.fill", accessibilityDescription: nil) != nil
                ? "paperplane.fill"
                : "arrow.up.forward"

            if let rocket = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration) {
                let rocketSize = rocket.size
                let target = NSRect(
                    x: rect.midX - rocketSize.width / 2,
                    y: rect.midY - rocketSize.height / 2 + 16 * scale,
                    width: rocketSize.width,
                    height: rocketSize.height
                )
                NSGraphicsContext.saveGraphicsState()
                let rocketShadow = NSShadow()
                rocketShadow.shadowColor = NSColor.black.withAlphaComponent(0.38)
                rocketShadow.shadowBlurRadius = 28 * scale
                rocketShadow.shadowOffset = NSSize(width: 0, height: -10 * scale)
                rocketShadow.set()
                rocket.draw(in: target)
                NSGraphicsContext.restoreGraphicsState()
            }

            // 内描边
            let rim = NSBezierPath(
                roundedRect: outer.insetBy(dx: 3 * scale, dy: 3 * scale),
                xRadius: 229 * scale,
                yRadius: 229 * scale
            )
            rim.lineWidth = 5 * scale
            NSColor.white.withAlphaComponent(0.28).setStroke()
            rim.stroke()

            return true
        }
    }
}
