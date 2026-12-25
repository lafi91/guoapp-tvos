import SwiftUI
import UIKit

// MARK: - 电视端设计规范（TV Design System）
//
// 全部电视端页面共用一套设计 token（与 redfruit 设计一致）：暖近黑背景、暖白文字与三档表面、
// 单一绯红强调色、tvOS HIG 字号阶梯（正文不小于 29）、统一圆角与焦点动效。
// 页面不要各自写死颜色和尺寸，一律从这里取值，保证整体设计语言一致。
// 例外：播放页的视频底色保持纯黑（黑边与 OLED 观感）。

enum TVTheme {
    // 布局
    static let pageInset: CGFloat = 64        // 页面左右安全边距
    static let posterPageInset: CGFloat = 32  // 海报页左右边距（pageInset 的一半，海报页用）
    static let sectionSpacing: CGFloat = 40   // 内容分区间距
    static let gridSpacing: CGFloat = 24      // 海报横向间距
    static let posterColumnSpacing: CGFloat = 32 // 海报列间距（比 gridSpacing 大，海报之间更疏）
    static let posterRadius: CGFloat = 14     // 海报圆角

    // 色彩：自适应「浅色柔光（新拟态暖白）」与「深色影院（暖近黑）」。
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    static let background = adaptive(
        light: UIColor(red: 245 / 255, green: 243 / 255, blue: 238 / 255, alpha: 1),
        dark: UIColor(red: 14 / 255, green: 11 / 255, blue: 12 / 255, alpha: 1)
    )
    static let accent = adaptive(
        light: UIColor(red: 232 / 255, green: 90 / 255, blue: 74 / 255, alpha: 1),
        dark: UIColor(red: 232 / 255, green: 54 / 255, blue: 74 / 255, alpha: 1)
    )
    static let accentGradient = LinearGradient(
        colors: [
            adaptive(
                light: UIColor(red: 242 / 255, green: 112 / 255, blue: 94 / 255, alpha: 1),
                dark: UIColor(red: 240 / 255, green: 78 / 255, blue: 96 / 255, alpha: 1)
            ),
            adaptive(
                light: UIColor(red: 226 / 255, green: 78 / 255, blue: 62 / 255, alpha: 1),
                dark: UIColor(red: 214 / 255, green: 40 / 255, blue: 60 / 255, alpha: 1)
            ),
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    /// 强调色按钮、海报角标、VIP 标签、开关圆点上的纯白文字/图标。
    static let onAccent = Color.white
    static let textPrimary = adaptive(
        light: UIColor(red: 30 / 255, green: 27 / 255, blue: 24 / 255, alpha: 1),
        dark: UIColor(red: 245 / 255, green: 241 / 255, blue: 238 / 255, alpha: 1)
    )
    /// 亮白焦点底板上的深炭色文字。
    static let ink = Color(red: 28 / 255, green: 24 / 255, blue: 22 / 255)
    static let textSecondary = adaptive(
        light: UIColor(red: 107 / 255, green: 101 / 255, blue: 93 / 255, alpha: 1),
        dark: UIColor(red: 245 / 255, green: 241 / 255, blue: 238 / 255, alpha: 0.72)
    )
    static let textTertiary = adaptive(
        light: UIColor(red: 154 / 255, green: 147 / 255, blue: 138 / 255, alpha: 1),
        dark: UIColor(red: 245 / 255, green: 241 / 255, blue: 238 / 255, alpha: 0.55)
    )
    static let surfaceCard = adaptive(
        light: UIColor(red: 250 / 255, green: 249 / 255, blue: 245 / 255, alpha: 1),
        dark: UIColor(red: 245 / 255, green: 241 / 255, blue: 238 / 255, alpha: 0.08)
    )
    static let surfaceDim = adaptive(
        light: UIColor(red: 239 / 255, green: 236 / 255, blue: 229 / 255, alpha: 1),
        dark: UIColor(red: 245 / 255, green: 241 / 255, blue: 238 / 255, alpha: 0.06)
    )
    static let surface = adaptive(
        light: UIColor(red: 250 / 255, green: 249 / 255, blue: 245 / 255, alpha: 1),
        dark: UIColor(red: 245 / 255, green: 241 / 255, blue: 238 / 255, alpha: 0.10)
    )
    static let surfaceBright = adaptive(
        light: UIColor(white: 1, alpha: 1),
        dark: UIColor(red: 245 / 255, green: 241 / 255, blue: 238 / 255, alpha: 0.18)
    )
    /// 浅色柔光新拟态高光 / 阴影 / 描边（深色模式下自动收敛）。
    static let shadowLight = adaptive(
        light: UIColor(white: 1, alpha: 0.92),
        dark: UIColor.clear
    )
    static let shadowDark = adaptive(
        light: UIColor(red: 170 / 255, green: 162 / 255, blue: 150 / 255, alpha: 0.32),
        dark: UIColor(white: 0, alpha: 0.55)
    )
    static let borderLight = adaptive(
        light: UIColor(white: 1, alpha: 0.88),
        dark: UIColor(white: 1, alpha: 0.08)
    )
    static let borderSubtle = adaptive(
        light: UIColor(red: 212 / 255, green: 205 / 255, blue: 195 / 255, alpha: 0.7),
        dark: UIColor(white: 1, alpha: 0.08)
    )

    /// 站源角标配色：聚合视图下快速区分内容来源。
    static func sourceColor(for source: String) -> Color {
        switch source {
        case "hongguo": return accent
        case "ikanbot": return Color(red: 46 / 255, green: 134 / 255, blue: 222 / 255)
        case "hanxiaoquan": return Color(red: 155 / 255, green: 89 / 255, blue: 182 / 255)
        default: return surfaceBright
        }
    }

    // 字号：tvOS HIG 文字样式（pt），正文不小于 body 29，从沙发上也看得清
    enum TextSize {
        /// 推荐页 hero 的剧名（比 title1 更大，从沙发上一眼看清）。
        static let hero: CGFloat = 84
        static let title1: CGFloat = 76
        static let title2: CGFloat = 57
        static let headline: CGFloat = 38
        static let callout: CGFloat = 31
        static let body: CGFloat = 29
        static let caption: CGFloat = 25
        static let caption2: CGFloat = 23
    }

    // 焦点动效：海报 / 卡片放大 10%、胶囊 10%、按钮 6%；0.18 秒缓出，不弹跳
    static let focusScale: CGFloat = 1.10     // 海报卡焦点放大
    static let chipScale: CGFloat = 1.10      // 小胶囊焦点放大
    static let buttonScale: CGFloat = 1.06    // 操作按钮焦点放大
    static let focusRing: CGFloat = 4         // 海报焦点白环宽度（画在海报外侧）
    static let focusAnimation = Animation.easeOut(duration: 0.18)
    static let pressAnimation = Animation.easeOut(duration: 0.12)

    // 海报网格：大屏横向约每行 7 张，随屏宽自适应
    static func posterColumns(minimum: CGFloat = 216) -> [GridItem] {
        [GridItem(.adaptive(minimum: minimum, maximum: minimum * 1.3), spacing: posterColumnSpacing)]
    }

    // 选集网格
    static func episodeColumns(minimum: CGFloat = 232) -> [GridItem] {
        [GridItem(.adaptive(minimum: minimum, maximum: minimum * 1.4), spacing: 16)]
    }
}

/// 应用显示名（火龙果短剧 / 真果鉴，构建时由 GUOAPP_DISPLAY_NAME 写入 Info.plist）。
let tvAppDisplayName: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "火龙果短剧"

/// 秒 → "mm:ss" / "h:mm:ss"，货架、详情、历史共用。
func tvTimecode(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%02d:%02d", minutes, secs)
}

// MARK: - 焦点动效

/// 按压反馈：遥控器确认瞬间轻微下压。
struct TVPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(TVTheme.pressAnimation, value: configuration.isPressed)
    }
}

/// 统一焦点视觉：浅色模式下为珊瑚红柔光描边 + 暖灰抬升阴影；深色模式下保持白环 + 投影。
/// 描边可关闭（自带描边逻辑的组件，如选集按钮）。
private struct TVFocusEffect: ViewModifier {
    var focused: Bool
    var scale: CGFloat
    var cornerRadius: CGFloat
    var stroke: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool { colorScheme != .dark }

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius + TVTheme.focusRing, style: .continuous)
                    .strokeBorder(
                        isLight ? TVTheme.accent.opacity(0.85) : TVTheme.textPrimary,
                        lineWidth: isLight ? 3.5 : TVTheme.focusRing
                    )
                    .padding(-TVTheme.focusRing)
                    .opacity(focused && stroke ? 1 : 0)
            )
            .scaleEffect(focused ? scale : 1)
            .shadow(
                color: focused ? (isLight ? TVTheme.accent.opacity(0.22) : .black.opacity(0.7)) : .clear,
                radius: focused ? (isLight ? 16 : 25) : 0,
                y: focused ? (isLight ? 6 : 24) : 0
            )
            .shadow(
                color: focused && isLight ? TVTheme.shadowDark : .clear,
                radius: focused ? 22 : 0,
                y: focused ? 16 : 0
            )
            .animation(TVTheme.focusAnimation, value: focused)
    }
}

extension View {
    /// 浅色柔光新拟态凸起双阴影（深色模式下自动透明化）。
    func tvNeumorphicShadow(isLight: Bool, radius: CGFloat = 10, offset: CGFloat = 5) -> some View {
        self
            .shadow(color: isLight ? TVTheme.shadowLight : .clear, radius: radius * 0.7, x: -offset, y: -offset)
            .shadow(color: isLight ? TVTheme.shadowDark : .clear, radius: radius, x: offset, y: offset + 1)
    }

    func tvFocusEffect(
        focused: Bool,
        scale: CGFloat = TVTheme.focusScale,
        cornerRadius: CGFloat = TVTheme.posterRadius,
        stroke: Bool = true
    ) -> some View {
        modifier(TVFocusEffect(
            focused: focused, scale: scale, cornerRadius: cornerRadius, stroke: stroke
        ))
    }
}

// MARK: - 胶囊筛选按钮

/// 分类 / 站源 / 榜单筛选胶囊。
/// 浅色模式下为柔光凸起胶囊（#FAF9F5 + 双阴影），选中为珊瑚红，焦点为纯白 + 珊瑚红描边；
/// 深色模式下保持高对比暗色样式。
struct TVChip: View {
    let title: String
    var isSelected = false
    var compact = false
    let action: () -> Void

    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool { colorScheme != .dark }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: compact ? TVTheme.TextSize.caption : TVTheme.TextSize.body, weight: .medium))
                .padding(.horizontal, compact ? 24 : 30)
                .padding(.vertical, compact ? 8 : 12)
                .foregroundColor(foregroundColor)
                .background(
                    Capsule()
                        .fill(backgroundColor)
                        .shadow(
                            color: isLight && !isSelected ? TVTheme.shadowLight : .clear,
                            radius: focused ? 6 : 4, x: -3, y: -3
                        )
                        .shadow(
                            color: shadowColor,
                            radius: focused ? 14 : (isSelected ? 10 : 8),
                            x: isSelected ? 0 : 4,
                            y: focused ? 8 : 5
                        )
                )
                .overlay(Capsule().strokeBorder(borderColor, lineWidth: focused && isLight ? 3 : 1))
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focused)
        .scaleEffect(focused ? TVTheme.chipScale : 1)
        .zIndex(focused ? 1 : 0)
        .animation(TVTheme.focusAnimation, value: focused)
    }

    private var backgroundColor: Color {
        if focused { return isLight ? .white : TVTheme.textPrimary }
        if isSelected { return TVTheme.accent }
        return TVTheme.surface
    }

    private var foregroundColor: Color {
        if focused { return isLight ? (isSelected ? TVTheme.accent : TVTheme.ink) : TVTheme.ink }
        if isSelected { return TVTheme.onAccent }
        return isLight ? TVTheme.textPrimary.opacity(0.85) : TVTheme.textSecondary
    }

    private var borderColor: Color {
        if focused && isLight { return TVTheme.accent }
        if isSelected { return .clear }
        return isLight ? TVTheme.borderLight : .clear
    }

    private var shadowColor: Color {
        if isSelected { return TVTheme.accent.opacity(focused ? 0.35 : 0.25) }
        return isLight ? TVTheme.shadowDark : .clear
    }
}

// MARK: - 操作按钮

/// 主操作按钮：品牌强调色渐变，焦点时在浅色模式下呈现纯白底 + 珊瑚红描边柔光。
struct TVPrimaryButton: View {
    let title: String
    var icon: String? = nil
    /// 准备中：图标换成加载圈。
    var isLoading = false
    let action: () -> Void

    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool { colorScheme != .dark }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if isLoading {
                    ProgressView()
                } else if let icon {
                    Image(systemName: icon)
                        .font(.system(size: TVTheme.TextSize.caption, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: TVTheme.TextSize.body, weight: .semibold))
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 19)
            .foregroundColor(focused ? (isLight ? TVTheme.accent : TVTheme.ink) : TVTheme.onAccent)
            .background(
                Capsule()
                    .fill(focused ? AnyShapeStyle(isLight ? Color.white : TVTheme.textPrimary) : AnyShapeStyle(TVTheme.accentGradient))
            )
            .overlay(
                Capsule()
                    .strokeBorder(focused && isLight ? TVTheme.accent : .clear, lineWidth: 3)
            )
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focused)
        .scaleEffect(focused ? TVTheme.buttonScale : 1)
        .shadow(
            color: isLight ? TVTheme.accent.opacity(focused ? 0.35 : 0.28) : .black.opacity(focused ? 0.5 : 0),
            radius: focused ? 20 : 12,
            y: focused ? 12 : 7
        )
        .animation(TVTheme.focusAnimation, value: focused)
    }
}

/// 次操作按钮：浅色模式下为柔光凸起胶囊，焦点时纯白 + 珊瑚红描边；深色模式下保持暗色毛玻璃感。
struct TVSecondaryButton: View {
    let title: String
    var icon: String? = nil
    let action: () -> Void

    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool { colorScheme != .dark }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: TVTheme.TextSize.caption, weight: .medium))
                }
                Text(title)
                    .font(.system(size: TVTheme.TextSize.body, weight: .medium))
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 19)
            .foregroundColor(focused ? TVTheme.ink : TVTheme.textPrimary)
            .background(
                Capsule()
                    .fill(focused ? (isLight ? Color.white : TVTheme.textPrimary) : (isLight ? TVTheme.surfaceCard : TVTheme.surfaceBright))
                    .tvNeumorphicShadow(isLight: isLight, radius: focused ? 14 : 9, offset: focused ? 6 : 4)
            )
            .overlay(
                Capsule()
                    .strokeBorder(focused && isLight ? TVTheme.accent : (isLight ? TVTheme.borderLight : .clear), lineWidth: focused && isLight ? 3 : 1)
            )
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focused)
        .scaleEffect(focused ? TVTheme.buttonScale : 1)
        .shadow(color: isLight ? .clear : .black.opacity(focused ? 0.5 : 0), radius: focused ? 20 : 0, y: focused ? 16 : 0)
        .animation(TVTheme.focusAnimation, value: focused)
    }
}

/// 次操作导航链接：外观与 TVSecondaryButton 完全一致，用于跳页型操作。
/// 走值链接（与全 App 的 Drama 跳转同一机制），不要用闭包目标链接：
/// tvOS 16 上闭包链接会被父视图重绘重复触发，把目标页盖住。
struct TVSecondaryLink<Value: Hashable>: View {
    let title: String
    var icon: String? = nil
    let value: Value

    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool { colorScheme != .dark }

    var body: some View {
        NavigationLink(value: value) {
            HStack(spacing: 12) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 24, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 26, weight: .medium))
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 19)
            .foregroundColor(focused ? TVTheme.ink : TVTheme.textPrimary)
            .background(
                Capsule()
                    .fill(focused ? (isLight ? Color.white : TVTheme.surfaceBright) : (isLight ? TVTheme.surfaceCard : TVTheme.surface))
                    .tvNeumorphicShadow(isLight: isLight, radius: focused ? 14 : 9, offset: focused ? 6 : 4)
            )
            .overlay(
                Capsule()
                    .strokeBorder(focused ? (isLight ? TVTheme.accent : Color.white.opacity(0.85)) : (isLight ? TVTheme.borderLight : .clear), lineWidth: 3)
            )
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focused)
        .scaleEffect(focused ? 1.05 : 1)
        .animation(TVTheme.focusAnimation, value: focused)
    }
}

// MARK: - 分区标题

/// 内容分区标题：图标 + 标题 + 可选的右侧补充信息。
struct TVSectionHeader: View {
    let title: String
    var icon: String? = nil
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: TVTheme.TextSize.caption, weight: .semibold))
                    .foregroundColor(TVTheme.accent)
            }
            Text(title)
                .font(.system(size: TVTheme.TextSize.callout, weight: .semibold))
            if let trailing {
                Spacer(minLength: 16)
                Text(trailing)
                    .font(.system(size: TVTheme.TextSize.caption2))
                    .foregroundColor(TVTheme.textTertiary)
            }
        }
    }
}

// MARK: - 进度条

/// 观看进度条：强调色填充，高度由调用方指定。
struct TVProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(TVTheme.textPrimary.opacity(0.14))
                Capsule()
                    .fill(TVTheme.accent)
                    .frame(width: max(0, min(1, fraction)) * geometry.size.width)
            }
        }
    }
}

// MARK: - 加载与状态视图

/// 行内加载态：转圈 + 说明文字，水平居中。
struct TVLoadingView: View {
    var label: String = "正在加载…"

    /// 支持 `TVLoadingView("xxx")` 位置写法。
    init(_ label: String = "正在加载…") {
        self.label = label
    }

    var body: some View {
        HStack(spacing: 14) {
            ProgressView()
            Text(label)
                .font(.system(size: TVTheme.TextSize.body))
                .foregroundColor(TVTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

/// 加载失败（redfruit 的 MessageView.failure）：「出了点问题」+ 一句说明（经 UserFacingError 处理）+ 重试。
struct TVFailureView: View {
    let message: String
    let retry: () -> Void

    init(message: String, retry: @escaping () -> Void) {
        self.message = message
        self.retry = retry
    }

    var body: some View {
        VStack(spacing: 28) {
            TVStatusView(icon: "exclamationmark.triangle", title: "出了点问题", message: message, expands: false)
            TVPrimaryButton(title: "重试", icon: "arrow.clockwise", action: retry)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 通用状态视图：空态 / 错误态 / 提示态。
/// `expands` 为 true 时撑满可用空间（页面级空态），false 时按内容收紧（区块内使用）。
struct TVStatusView: View {
    var icon: String = "sparkles"
    var title: String
    var message: String? = nil
    var expands = true
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool { colorScheme != .dark }

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(TVTheme.surfaceCard)
                    .frame(width: 108, height: 108)
                    .tvNeumorphicShadow(isLight: isLight, radius: 12, offset: 5)
                    .overlay(
                        Circle()
                            .strokeBorder(isLight ? TVTheme.accent.opacity(0.65) : .clear, lineWidth: 3)
                    )
                    .shadow(color: isLight ? TVTheme.accent.opacity(0.18) : .clear, radius: 14)
                Image(systemName: icon)
                    .font(.system(size: 44, weight: .medium))
                    .foregroundColor(isLight ? TVTheme.accent : TVTheme.textSecondary)
            }
            Text(title)
                .font(.system(size: TVTheme.TextSize.callout, weight: .semibold))
                .foregroundColor(TVTheme.textPrimary)
            if let message {
                Text(message)
                    .font(.system(size: TVTheme.TextSize.body))
                    .foregroundColor(TVTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .frame(maxWidth: 660)
            }
        }
        .frame(
            maxWidth: expands ? .infinity : nil,
            maxHeight: expands ? .infinity : nil
        )
    }
}

// MARK: - 选集按钮

/// 选集格子：标题 + VIP 角标 + 已看进度条。
/// 「上次看到」的分集用强调色圆点与描边标出。
struct TVEpisodeButton: View {
    let title: String
    var vip = false
    var progress: Double? = nil
    var isCurrent = false
    let action: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    if isCurrent {
                        Circle()
                            .fill(TVTheme.accent)
                            .frame(width: 10, height: 10)
                    }
                    Text(title)
                        .font(.system(size: TVTheme.TextSize.caption, weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if vip {
                        Text("VIP")
                            .font(.system(size: TVTheme.TextSize.caption2, weight: .bold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(TVTheme.accent))
                            .foregroundColor(TVTheme.onAccent)
                    }
                }
                if let progress, progress > 0.005 {
                    TVProgressBar(fraction: progress)
                        .frame(height: 5)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(focused ? TVTheme.textPrimary : TVTheme.surface)
            )
            .foregroundColor(focused ? TVTheme.ink : TVTheme.textPrimary)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        focused ? TVTheme.textPrimary : TVTheme.accent.opacity(isCurrent ? 0.85 : 0),
                        lineWidth: focused ? 4 : 2
                    )
            )
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focused)
        .tvFocusEffect(focused: focused, scale: 1.04, cornerRadius: 14, stroke: false)
        .zIndex(focused ? 1 : 0)
    }
}

// MARK: - 设置页组件

/// 设置分组：小标题 + 圆角分组容器。
struct TVSettingGroup<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool { colorScheme != .dark }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.system(size: TVTheme.TextSize.callout, weight: .semibold))
                .foregroundColor(TVTheme.textSecondary)
                .padding(.leading, 6)
            VStack(spacing: 0) {
                content()
            }
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(isLight ? TVTheme.surfaceCard : TVTheme.surfaceDim)
                    .tvNeumorphicShadow(isLight: isLight, radius: 12, offset: 5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(isLight ? TVTheme.borderLight : .clear, lineWidth: 1)
            )
        }
    }
}

/// 设置行容器：整行可聚焦，浅色模式下焦点提亮为纯白并带珊瑚红细描边。
struct TVSettingRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder var label: () -> Label

    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool { colorScheme != .dark }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                label()
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundColor(TVTheme.textPrimary)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(focused ? (isLight ? Color.white : TVTheme.surfaceBright) : .clear)
                    .shadow(color: focused && isLight ? TVTheme.shadowDark : .clear, radius: 10, y: 5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(focused && isLight ? TVTheme.accent.opacity(0.65) : .clear, lineWidth: 2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(TVPressButtonStyle())
        .focused($focused)
        .animation(TVTheme.focusAnimation, value: focused)
    }
}

/// 分组内行分隔线。
struct TVSettingDivider: View {
    var body: some View {
        Rectangle()
            .fill(TVTheme.borderSubtle)
            .frame(height: 1)
            .padding(.leading, 28)
    }
}

/// 迷你开关：设置行右侧的状态指示（选中即切换，无需独立滑块）。
struct TVSwitchMini: View {
    let isOn: Bool

    var body: some View {
        ZStack(alignment: .center) {
            Capsule()
                .fill(isOn ? TVTheme.accent : TVTheme.borderSubtle)
                .frame(width: 58, height: 32)
            Circle()
                .fill(TVTheme.onAccent)
                .frame(width: 26, height: 26)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                .offset(x: isOn ? 13 : -13)
        }
    }
}

/// 值选择行：展示当前值，点按弹出选项面板。
struct TVValueRow: View {
    let title: String
    let value: String
    let action: () -> Void

    var body: some View {
        TVSettingRow(action: action) {
            HStack {
                Text(title)
                    .font(.system(size: TVTheme.TextSize.body, weight: .medium))
                Spacer()
                Text(value)
                    .font(.system(size: TVTheme.TextSize.body))
                    .foregroundColor(TVTheme.textSecondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: TVTheme.TextSize.caption2, weight: .semibold))
                    .foregroundColor(TVTheme.textTertiary)
            }
        }
    }
}

/// 开关行：点按整行即切换。
struct TVToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        TVSettingRow {
            isOn.toggle()
        } label: {
            HStack {
                Text(title)
                    .font(.system(size: TVTheme.TextSize.body, weight: .medium))
                Spacer()
                TVSwitchMini(isOn: isOn)
            }
        }
    }
}

// MARK: - 选项弹窗

/// 弹窗选项。
struct TVOption<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var id: Value { value }
}

/// 设置选项弹窗：tvOS 居中卡片，默认聚焦当前选中项，
/// 遥控器上下移动、确认即选择并关闭。
struct TVOptionSheet<Value: Hashable>: View {
    let title: String
    let options: [TVOption<Value>]
    @Binding var selection: Value

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Value?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: TVTheme.TextSize.headline, weight: .semibold))
                .padding(.bottom, 16)
            ForEach(options) { option in
                Button {
                    selection = option.value
                    dismiss()
                } label: {
                    HStack {
                        Text(option.label)
                            .font(.system(size: TVTheme.TextSize.body, weight: option.value == selection ? .semibold : .regular))
                        Spacer()
                        if option.value == selection {
                            Image(systemName: "checkmark")
                                .font(.system(size: TVTheme.TextSize.caption, weight: .semibold))
                                .foregroundColor(TVTheme.accent)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 18)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(focused == option.value ? TVTheme.surfaceBright : .clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(TVPressButtonStyle())
                .focused($focused, equals: option.value)
            }
        }
        .padding(32)
        .frame(width: 560)
        .onAppear {
            DispatchQueue.main.async { focused = selection }
        }
    }
}

// MARK: - 内容货架

/// 横向内容货架：分区标题 + 横向滚动卡片列。
/// 焦点在卡片间移动时由系统焦点引擎自动滚动。
struct TVShelfRow<Cards: View>: View {
    let title: String
    var icon: String? = nil
    @ViewBuilder var cards: () -> Cards

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            TVSectionHeader(title: title, icon: icon)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: TVTheme.gridSpacing) {
                    cards()
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 2)
            }
        }
    }
}
