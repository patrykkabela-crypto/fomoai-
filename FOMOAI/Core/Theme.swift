import SwiftUI

// MARK: - Colors

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }

    static let appBG = Color(hex: 0x07080C)
    static let card = Color(hex: 0x11131B)
    static let cardAlt = Color(hex: 0x181B26)
    static let lime = Color(hex: 0xC6FF4D)
    static let violet = Color(hex: 0x8B5CF6)
    static let pink = Color(hex: 0xFF5C8A)
    static let textSecondary = Color(hex: 0x9AA0B4)
    static let positive = Color(hex: 0x4ADE80)
    static let negative = Color(hex: 0xFF6B6B)
    static let warning = Color(hex: 0xFBBF24)
}

// MARK: - Formatting

enum Fmt {
    private static let currency: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = 2
        return f
    }()

    private static let wholeCurrency: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.maximumFractionDigits = 0
        return f
    }()

    private static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    static func money(_ value: Double) -> String {
        currency.string(from: NSNumber(value: value)) ?? "$0.00"
    }

    static func moneyWhole(_ value: Double) -> String {
        wholeCurrency.string(from: NSNumber(value: value)) ?? "$0"
    }

    static func compactMoney(_ value: Double) -> String {
        let absValue = abs(value)
        if absValue >= 1_000_000 { return String(format: "$%.1fM", value / 1_000_000) }
        if absValue >= 1_000 { return String(format: "$%.1fK", value / 1_000) }
        return moneyWhole(value)
    }

    static func percent(_ value: Double, signed: Bool = true, decimals: Int = 1) -> String {
        let sign = signed && value > 0 ? "+" : ""
        return "\(sign)\(String(format: "%.\(decimals)f", value * 100))%"
    }

    static func number(_ value: Double, decimals: Int = 2) -> String {
        String(format: "%.\(decimals)f", value)
    }

    static func qty(_ value: Double) -> String {
        value == value.rounded() ? String(format: "%.0f", value) : String(format: "%.4f", value)
    }

    static func timeAgo(_ date: Date) -> String {
        if abs(date.timeIntervalSinceNow) < 45 { return "just now" }
        return relative.localizedString(for: date, relativeTo: Date())
    }

    static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - Background

struct AppBackground: View {
    var body: some View {
        ZStack {
            Color.appBG
            RadialGradient(
                colors: [Color.violet.opacity(0.20), .clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 460
            )
            RadialGradient(
                colors: [Color.lime.opacity(0.09), .clear],
                center: .bottomTrailing,
                startRadius: 0,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
    }
}

// MARK: - Cards

struct CardModifier: ViewModifier {
    var padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
            )
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        modifier(CardModifier(padding: padding))
    }
}

// MARK: - Small components

struct Pill: View {
    var text: String
    var tint: Color = .lime

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .tracking(0.7)
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(tint.opacity(0.14)))
    }
}

struct StatusDot: View {
    var on: Bool
    var tint: Color = .positive

    var body: some View {
        Circle()
            .fill(on ? tint : Color.textSecondary.opacity(0.5))
            .frame(width: 7, height: 7)
            .shadow(color: on ? tint.opacity(0.8) : .clear, radius: 4)
    }
}

struct GradientAvatar: View {
    var name: String
    var size: CGFloat = 46

    private var colors: [Color] {
        let palettes: [[Color]] = [
            [.lime, .positive],
            [.violet, .pink],
            [.pink, .orange],
            [.cyan, .violet],
            [.orange, .pink],
            [.green, .cyan]
        ]
        let index = abs(name.unicodeScalars.reduce(0) { $0 + Int($1.value) }) % palettes.count
        return palettes[index]
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            Text(initials)
                .font(.system(size: size * 0.34, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.appBG.opacity(0.85))
        }
        .frame(width: size, height: size)
    }

    private var initials: String {
        let parts = name.split(separator: " ")
        return String(parts.prefix(2).compactMap(\.first)).uppercased()
    }
}

struct SparklineView: View {
    var values: [Double]
    var tint: Color = .lime

    var body: some View {
        GeometryReader { geo in
            let points = normalized(in: geo.size)
            Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() {
                    path.addLine(to: point)
                }
            }
            .stroke(
                LinearGradient(colors: [tint.opacity(0.25), tint], startPoint: .leading, endPoint: .trailing),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            )
        }
        .frame(height: 34)
    }

    private func normalized(in size: CGSize) -> [CGPoint] {
        guard values.count > 1 else { return [] }
        let minValue = values.min() ?? 0
        let maxValue = values.max() ?? 1
        let spread = max(maxValue - minValue, 0.0001)
        return values.enumerated().map { index, value in
            let x = size.width * CGFloat(index) / CGFloat(values.count - 1)
            let y = size.height - (CGFloat((value - minValue) / spread) * (size.height - 4) + 2)
            return CGPoint(x: x, y: y)
        }
    }
}

struct StatTile: View {
    var label: String
    var value: String
    var tint: Color = .white
    var icon: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(tint)
                }
                Text(label.uppercased())
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .tracking(0.5)
                    .foregroundStyle(Color.textSecondary)
            }
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 12)
    }
}

struct SectionHeader: View {
    var title: String
    var action: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(Color.textSecondary)
            Spacer()
            if let action, let onAction {
                Button(action: onAction) {
                    Text(action)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.lime)
                }
            }
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .bold, design: .rounded))
            .foregroundStyle(Color.appBG)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.lime)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.cardAlt)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08))
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct EmptyStateView: View {
    var icon: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Color.textSecondary)
            Text(title)
                .font(.system(size: 15, weight: .bold, design: .rounded))
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .card()
    }
}
