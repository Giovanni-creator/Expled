import AppKit
import Foundation

enum CardTextureRenderer {
    // Tuned 2x Retina aspect matching cardWidth:cardHeight (2.65 : 1.92) for crisp 1:1 pixel mapping without mipmap blur
    static let cardPixelSize = CGSize(width: 720, height: 520)

    private static func renderToCGImage(size: CGSize, draw: (NSRect) -> Void) -> CGImage? {
        let width = Int(size.width)
        let height = Int(size.height)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }

        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            return nil
        }
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        ctx.shouldAntialias = true

        let cg = ctx.cgContext
        cg.setAllowsAntialiasing(true)
        cg.setShouldAntialias(true)
        cg.setAllowsFontSmoothing(true)
        cg.setShouldSmoothFonts(true)
        cg.setAllowsFontSubpixelPositioning(true)
        cg.setShouldSubpixelPositionFonts(true)

        let bounds = NSRect(origin: .zero, size: size)
        NSColor.clear.setFill()
        bounds.fill()

        draw(bounds)
        ctx.flushGraphics()
        return rep.cgImage
    }

    private static func font(size: CGFloat, weight: NSFont.Weight, theme: VisualTheme) -> NSFont {
        if theme.useMonospaceFont {
            return NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        }
        return NSFont.systemFont(ofSize: size, weight: weight)
    }

    private static func drawSubtleThemeFinish(in bounds: NSRect, path: NSBezierPath, theme: VisualTheme) {
        switch theme {
        case .glass:
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            let sheen = NSBezierPath()
            sheen.move(to: NSPoint(x: 0, y: bounds.height))
            sheen.line(to: NSPoint(x: bounds.width * 0.65, y: bounds.height))
            sheen.line(to: NSPoint(x: bounds.width * 0.20, y: bounds.height * 0.42))
            sheen.line(to: NSPoint(x: 0, y: bounds.height * 0.60))
            sheen.close()
            if let g = NSGradient(
                starting: NSColor.white.withAlphaComponent(0.13),
                ending: NSColor.white.withAlphaComponent(0.0)
            ) {
                g.draw(in: sheen, angle: -55)
            }
            NSGraphicsContext.restoreGraphicsState()

        case .retro:
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            NSColor(calibratedRed: 0.0, green: 0.14, blue: 0.05, alpha: 0.18).setFill()
            var y: CGFloat = 0
            while y < bounds.height {
                NSRect(x: 0, y: y, width: bounds.width, height: 2).fill()
                y += 8
            }
            NSGraphicsContext.restoreGraphicsState()

        case .matteDark, .neon:
            break
        }
    }

    static func renderCard(
        item: FileItem,
        icon: NSImage,
        isSelected: Bool,
        isHovered: Bool,
        theme: VisualTheme = .matteDark,
        isDimmed: Bool = false,
        isXRay: Bool = false,
        lensBadge: String? = nil,
        overrideSubtitle: String? = nil,
        heatIntensity: Double = 0.0
    ) -> Any {
        let size = cardPixelSize
        let cgImage = renderToCGImage(size: size) { bounds in
            let cornerRadius: CGFloat = theme == .retro ? 8 : 34
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 6), xRadius: cornerRadius, yRadius: cornerRadius)

            let baseAlpha: CGFloat = isDimmed ? 0.42 : (theme == .glass ? 0.72 : 0.96)
            let bgFill: NSColor

            if isXRay {
                bgFill = NSColor(calibratedRed: 0.10, green: 0.14, blue: 0.20, alpha: 0.94)
            } else {
                switch theme {
                case .matteDark:
                    if heatIntensity > 0.45 {
                        let h = CGFloat(min(1.0, heatIntensity))
                        bgFill = NSColor(calibratedRed: 0.13 + 0.06 * h, green: 0.13 + 0.02 * h, blue: 0.14, alpha: baseAlpha)
                    } else if isSelected {
                        bgFill = NSColor(calibratedRed: 0.15, green: 0.17, blue: 0.20, alpha: baseAlpha)
                    } else if item.isNavigableFolder {
                        bgFill = NSColor(calibratedRed: 0.115, green: 0.125, blue: 0.145, alpha: baseAlpha)
                    } else {
                        bgFill = NSColor(calibratedRed: 0.10, green: 0.108, blue: 0.125, alpha: baseAlpha)
                    }
                case .neon:
                    bgFill = isSelected
                        ? NSColor(calibratedRed: 0.07, green: 0.12, blue: 0.22, alpha: baseAlpha)
                        : NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.14, alpha: baseAlpha)
                case .glass:
                    bgFill = NSColor(calibratedRed: 0.16, green: 0.22, blue: 0.32, alpha: baseAlpha)
                case .retro:
                    bgFill = NSColor(calibratedRed: 0.03, green: 0.08, blue: 0.045, alpha: baseAlpha)
                }
            }

            bgFill.setFill()
            path.fill()
            drawSubtleThemeFinish(in: bounds, path: path, theme: theme)

            let accent: NSColor
            if heatIntensity > 0.55 && theme == .matteDark {
                accent = NSColor(calibratedRed: 0.80, green: 0.62, blue: 0.44, alpha: 1.0)
            } else if isXRay {
                accent = theme.primaryAccentNSColor
            } else {
                accent = theme.categoryAccent(for: item.category)
            }

            // Minimalist hairline border (no thick top stripes, no noisy boxes!)
            let borderColor: NSColor
            let lineWidth: CGFloat
            if isSelected {
                borderColor = theme == .matteDark ? NSColor(calibratedWhite: 0.85, alpha: 0.90) : theme.primaryAccentNSColor
                lineWidth = 4.5
            } else if isHovered {
                borderColor = theme == .neon || theme == .retro ? accent.withAlphaComponent(0.90) : NSColor(calibratedWhite: 0.65, alpha: 0.65)
                lineWidth = 3.0
            } else if isXRay {
                borderColor = theme.primaryAccentNSColor.withAlphaComponent(0.45)
                lineWidth = 2.5
            } else if theme == .glass {
                borderColor = NSColor.white.withAlphaComponent(0.24)
                lineWidth = 2.0
            } else if theme == .neon || theme == .retro {
                borderColor = accent.withAlphaComponent(0.32)
                lineWidth = 2.2
            } else {
                borderColor = NSColor.white.withAlphaComponent(0.09)
                lineWidth = 1.8
            }
            borderColor.setStroke()
            path.lineWidth = lineWidth
            path.stroke()

            // Minimal contextual pill ONLY when genuinely informative (HOY, ×2 COPIAS, PESADO, RAYOS X)
            if let badge = lensBadge ?? (isXRay ? "INTERIOR" : nil) {
                let badgeAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedSystemFont(ofSize: 21, weight: .semibold),
                    .foregroundColor: theme == .retro ? accent : NSColor(calibratedWhite: 0.92, alpha: 0.95)
                ]
                let bSize = (badge as NSString).size(withAttributes: badgeAttrs)
                let bRect = NSRect(x: size.width - bSize.width - 54, y: size.height - 70, width: bSize.width + 24, height: 36)
                let bBg = NSBezierPath(roundedRect: bRect, xRadius: theme == .retro ? 5 : 12, yRadius: theme == .retro ? 5 : 12)
                accent.withAlphaComponent(0.22).setFill()
                bBg.fill()
                (badge as NSString).draw(
                    in: NSRect(x: bRect.minX + 12, y: bRect.minY + 5, width: bSize.width, height: 26),
                    withAttributes: badgeAttrs
                )
            }

            // Clean floating macOS icon / thumbnail (no heavy container box behind it!)
            let iconBox = NSRect(x: (size.width - 210) / 2, y: 204, width: 210, height: 210)
            let aspect = icon.size.width > 0 && icon.size.height > 0
                ? icon.size.width / icon.size.height
                : 1.0
            var drawRect = iconBox
            if aspect > 1 {
                let h = iconBox.width / aspect
                drawRect = NSRect(x: iconBox.minX, y: iconBox.midY - h / 2, width: iconBox.width, height: h)
            } else {
                let w = iconBox.height * aspect
                drawRect = NSRect(x: iconBox.midX - w / 2, y: iconBox.minY, width: w, height: iconBox.height)
            }
            icon.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: isDimmed ? 0.50 : 0.96)

            // Razor-sharp filename
            let titleStyle = NSMutableParagraphStyle()
            titleStyle.alignment = .center
            titleStyle.lineBreakMode = .byTruncatingMiddle

            let titleColor = theme == .retro
                ? NSColor(calibratedRed: 0.76, green: 0.99, blue: 0.82, alpha: isDimmed ? 0.55 : 0.98)
                : NSColor(calibratedWhite: 0.95, alpha: isDimmed ? 0.55 : 0.98)

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: font(size: 40, weight: .medium, theme: theme),
                .foregroundColor: titleColor,
                .paragraphStyle: titleStyle
            ]
            let titleRect = NSRect(x: 34, y: 98, width: size.width - 68, height: 56)
            (item.name as NSString).draw(in: titleRect, withAttributes: titleAttrs)

            // Understated subtitle with a quiet tiny category dot
            let rawSub = overrideSubtitle ?? item.formattedSize
            let subtitle = item.isHidden ? "Oculto · \(rawSub)" : rawSub
            let subColor = theme == .retro
                ? NSColor(calibratedRed: 0.46, green: 0.84, blue: 0.56, alpha: 0.85)
                : NSColor(calibratedWhite: 0.64, alpha: 0.88)
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: font(size: 25, weight: .regular, theme: theme),
                .foregroundColor: subColor
            ]
            let subSize = (subtitle as NSString).size(withAttributes: subAttrs)
            let dotSize: CGFloat = 10
            let totalSubW = min(size.width - 80, dotSize + 10 + subSize.width)
            let startX = (size.width - totalSubW) / 2.0

            let dotRect = NSRect(x: startX, y: 55, width: dotSize, height: dotSize)
            accent.withAlphaComponent(0.85).setFill()
            NSBezierPath(ovalIn: dotRect).fill()

            (subtitle as NSString).draw(
                in: NSRect(x: startX + dotSize + 10, y: 44, width: totalSubW - dotSize - 10, height: 34),
                withAttributes: subAttrs
            )
        }
        return cgImage ?? NSColor.darkGray
    }

    /// Ultra-clean borderless typographic layer header (no heavy banner box!)
    static func renderLayerHeader(
        title: String,
        depthIndex: Int,
        itemCount: Int,
        isActive: Bool,
        theme: VisualTheme = .matteDark,
        subtitleTag: String? = nil
    ) -> Any {
        let size = CGSize(width: 1280, height: 124)
        let cgImage = renderToCGImage(size: size) { _ in
            // Thin subtle underline hairline
            let lineColor = theme == .matteDark
                ? NSColor.white.withAlphaComponent(isActive ? 0.14 : 0.05)
                : theme.primaryAccentNSColor.withAlphaComponent(isActive ? 0.35 : 0.12)
            lineColor.setFill()
            NSRect(x: 24, y: 12, width: size.width - 48, height: 2).fill()

            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 30, weight: .semibold),
                .foregroundColor: theme.primaryAccentNSColor.withAlphaComponent(isActive ? 0.90 : 0.45)
            ]
            ("Z-\(depthIndex)" as NSString).draw(at: NSPoint(x: 28, y: 42), withAttributes: badgeAttrs)

            let titleStyle = NSMutableParagraphStyle()
            titleStyle.lineBreakMode = .byTruncatingMiddle
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: font(size: 46, weight: .semibold, theme: theme),
                .foregroundColor: (theme == .retro ? NSColor(calibratedRed: 0.74, green: 0.98, blue: 0.80, alpha: 1.0) : NSColor(calibratedWhite: 0.94, alpha: 1.0)).withAlphaComponent(isActive ? 0.96 : 0.45),
                .paragraphStyle: titleStyle
            ]
            (title as NSString).draw(
                in: NSRect(x: 146, y: 34, width: 740, height: 60),
                withAttributes: titleAttrs
            )

            let countStyle = NSMutableParagraphStyle()
            countStyle.alignment = .right
            let countAttrs: [NSAttributedString.Key: Any] = [
                .font: font(size: 28, weight: .regular, theme: theme),
                .foregroundColor: NSColor(calibratedWhite: 0.65, alpha: isActive ? 0.85 : 0.40),
                .paragraphStyle: countStyle
            ]
            let countLabel = subtitleTag ?? (itemCount == 1 ? "1 elemento" : "\(itemCount) elementos")
            (countLabel as NSString).draw(
                in: NSRect(x: 900, y: 44, width: 352, height: 40),
                withAttributes: countAttrs
            )
        }
        return cgImage ?? NSColor.clear
    }

    static func renderClusterHeader(title: String, count: Int, theme: VisualTheme = .matteDark) -> Any {
        let size = CGSize(width: 640, height: 96)
        let cgImage = renderToCGImage(size: size) { _ in
            theme.primaryAccentNSColor.withAlphaComponent(0.28).setFill()
            NSRect(x: 16, y: 10, width: size.width - 32, height: 2).fill()

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: font(size: 36, weight: .semibold, theme: theme),
                .foregroundColor: NSColor(calibratedWhite: 0.92, alpha: 0.95)
            ]
            (title as NSString).draw(at: NSPoint(x: 18, y: 30), withAttributes: titleAttrs)

            let countStyle = NSMutableParagraphStyle()
            countStyle.alignment = .right
            let countAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 30, weight: .medium),
                .foregroundColor: theme.primaryAccentNSColor,
                .paragraphStyle: countStyle
            ]
            ("\(count)" as NSString).draw(in: NSRect(x: 470, y: 32, width: 152, height: 40), withAttributes: countAttrs)
        }
        return cgImage ?? NSColor.clear
    }

    static func renderGridTexture(theme: VisualTheme = .matteDark) -> Any {
        let size = CGSize(width: 256, height: 256)
        let cgImage = renderToCGImage(size: size) { _ in
            theme.gridLineNSColor.setStroke()
            let path = NSBezierPath()
            path.lineWidth = 1.6
            path.move(to: NSPoint(x: 0, y: 1))
            path.line(to: NSPoint(x: size.width, y: 1))
            path.move(to: NSPoint(x: 1, y: 0))
            path.line(to: NSPoint(x: 1, y: size.height))
            path.stroke()
        }
        return cgImage ?? NSColor.clear
    }

    static func renderTopographicGroundTexture(theme: VisualTheme = .matteDark) -> Any {
        let size = CGSize(width: 512, height: 512)
        let cgImage = renderToCGImage(size: size) { _ in
            theme.gridLineNSColor.withAlphaComponent(0.11).setStroke()
            let minor = NSBezierPath()
            minor.lineWidth = 1.2
            for step in 1..<4 {
                let p = CGFloat(step) * 128.0
                minor.move(to: NSPoint(x: p, y: 0))
                minor.line(to: NSPoint(x: p, y: 512))
                minor.move(to: NSPoint(x: 0, y: p))
                minor.line(to: NSPoint(x: 512, y: p))
            }
            minor.stroke()

            theme.gridLineNSColor.withAlphaComponent(0.32).setStroke()
            let major = NSBezierPath()
            major.lineWidth = 2.0
            major.move(to: NSPoint(x: 0, y: 2))
            major.line(to: NSPoint(x: 512, y: 2))
            major.move(to: NSPoint(x: 2, y: 0))
            major.line(to: NSPoint(x: 2, y: 512))
            major.stroke()

            theme.primaryAccentNSColor.withAlphaComponent(0.45).setStroke()
            let cross = NSBezierPath()
            cross.lineWidth = 2.5
            cross.move(to: NSPoint(x: 2, y: 16))
            cross.line(to: NSPoint(x: 2, y: 0))
            cross.move(to: NSPoint(x: 0, y: 2))
            cross.line(to: NSPoint(x: 16, y: 2))
            cross.stroke()
        }
        return cgImage ?? NSColor.clear
    }

    static func renderEmptyMessage(_ message: String, theme: VisualTheme = .matteDark) -> Any {
        let size = CGSize(width: 960, height: 180)
        let cgImage = renderToCGImage(size: size) { _ in
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font(size: 38, weight: .regular, theme: theme),
                .foregroundColor: NSColor(calibratedWhite: 0.64, alpha: 0.85),
                .paragraphStyle: style
            ]
            (message as NSString).draw(in: NSRect(x: 32, y: 66, width: size.width - 64, height: 52), withAttributes: attrs)
        }
        return cgImage ?? NSColor.clear
    }

    static func renderMapNode(
        name: String,
        depth: Int,
        isCurrent: Bool,
        isOnActivePath: Bool,
        isHovered: Bool,
        childCount: Int,
        theme: VisualTheme = .matteDark,
        metricLabel: String? = nil,
        elevationRatio: Double = 0.2
    ) -> Any {
        let size = CGSize(width: 680, height: 268)
        let cgImage = renderToCGImage(size: size) { bounds in
            let radius: CGFloat = theme == .retro ? 8 : 30
            let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 6), xRadius: radius, yRadius: radius)

            let e = CGFloat(max(0.0, min(1.0, elevationRatio)))
            let bgColor: NSColor
            switch theme {
            case .matteDark:
                if isCurrent {
                    bgColor = NSColor(calibratedRed: 0.20, green: 0.25, blue: 0.33, alpha: 0.98)
                } else if isOnActivePath {
                    bgColor = NSColor(calibratedRed: 0.15 + 0.04 * e, green: 0.18 + 0.04 * e, blue: 0.22 + 0.05 * e, alpha: 0.98)
                } else {
                    bgColor = NSColor(calibratedRed: 0.11 + 0.05 * e, green: 0.12 + 0.04 * e, blue: 0.14 + 0.04 * e, alpha: 0.97)
                }
            case .neon:
                bgColor = isCurrent
                    ? NSColor(calibratedRed: 0.09, green: 0.18, blue: 0.34, alpha: 0.98)
                    : NSColor(calibratedRed: 0.05 + 0.06 * e, green: 0.07 + 0.06 * e, blue: 0.16 + 0.10 * e, alpha: 0.97)
            case .glass:
                bgColor = NSColor(calibratedRed: 0.18 + 0.08 * e, green: 0.26 + 0.08 * e, blue: 0.38 + 0.08 * e, alpha: isCurrent ? 0.92 : 0.80)
            case .retro:
                bgColor = isCurrent
                    ? NSColor(calibratedRed: 0.06, green: 0.22, blue: 0.11, alpha: 0.98)
                    : NSColor(calibratedRed: 0.03 + 0.04 * e, green: 0.09 + 0.09 * e, blue: 0.05 + 0.04 * e, alpha: 0.97)
            }
            bgColor.setFill()
            path.fill()
            drawSubtleThemeFinish(in: bounds, path: path, theme: theme)

            let borderColor: NSColor
            let lineWidth: CGFloat
            if isCurrent {
                borderColor = theme == .matteDark ? NSColor(calibratedWhite: 0.88, alpha: 0.96) : theme.primaryAccentNSColor
                lineWidth = 6.0
            } else if isHovered {
                borderColor = theme.primaryAccentNSColor.withAlphaComponent(0.92)
                lineWidth = 4.5
            } else if isOnActivePath {
                borderColor = theme.primaryAccentNSColor.withAlphaComponent(0.70)
                lineWidth = 3.5
            } else {
                borderColor = theme == .glass
                    ? NSColor.white.withAlphaComponent(0.26 + 0.16 * e)
                    : theme.primaryAccentNSColor.withAlphaComponent(0.20 + 0.24 * e)
                lineWidth = 2.5
            }
            borderColor.setStroke()
            path.lineWidth = lineWidth
            path.stroke()

            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 28, weight: .semibold),
                .foregroundColor: theme.primaryAccentNSColor
            ]
            ("N\(depth)" as NSString).draw(at: NSPoint(x: 34, y: size.height - 72), withAttributes: badgeAttrs)

            let rightLabel: String
            if let metricLabel {
                rightLabel = metricLabel
            } else if childCount > 0 {
                rightLabel = childCount == 1 ? "1 rama" : "\(childCount) ramas"
            } else {
                rightLabel = ""
            }
            if !rightLabel.isEmpty {
                let subStyle = NSMutableParagraphStyle()
                subStyle.alignment = .right
                let subAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedSystemFont(ofSize: 26, weight: .semibold),
                    .foregroundColor: theme == .retro
                        ? theme.secondaryAccentNSColor
                        : NSColor(calibratedWhite: 0.78 + 0.16 * e, alpha: 0.95),
                    .paragraphStyle: subStyle
                ]
                (rightLabel as NSString).draw(
                    in: NSRect(x: 200, y: size.height - 74, width: size.width - 234, height: 42),
                    withAttributes: subAttrs
                )
            }

            let titleStyle = NSMutableParagraphStyle()
            titleStyle.alignment = .center
            titleStyle.lineBreakMode = .byTruncatingMiddle
            let titleColor = theme == .retro
                ? NSColor(calibratedRed: 0.74, green: 0.99, blue: 0.80, alpha: 0.98)
                : NSColor(calibratedWhite: isCurrent ? 0.98 : 0.93, alpha: 0.98)
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: font(size: 46, weight: isCurrent ? .bold : .semibold, theme: theme),
                .foregroundColor: titleColor,
                .paragraphStyle: titleStyle
            ]
            (name as NSString).draw(
                in: NSRect(x: 30, y: 58, width: size.width - 60, height: 74),
                withAttributes: titleAttrs
            )
        }
        return cgImage ?? NSColor.darkGray
    }
}
