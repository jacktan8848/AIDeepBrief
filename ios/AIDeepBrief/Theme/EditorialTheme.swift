import SwiftUI
import UIKit

enum EditorialTheme {
    // MARK: - Adaptive Editorial Palette (harmonized with assets/style.css)
    static let paper = Color(
        light: UIColor(red: 0.980, green: 0.973, blue: 0.961, alpha: 1.0), // #FAF8F5
        dark:  UIColor(red: 0.075, green: 0.071, blue: 0.063, alpha: 1.0)  // #131210
    )

    static let surface = Color(
        light: UIColor(red: 1.000, green: 1.000, blue: 1.000, alpha: 1.0), // #FFFFFF
        dark:  UIColor(red: 0.110, green: 0.102, blue: 0.090, alpha: 1.0)  // #1C1A17
    )

    static let surfaceSubtle = Color(
        light: UIColor(red: 0.953, green: 0.937, blue: 0.914, alpha: 1.0), // #F3EFE9
        dark:  UIColor(red: 0.145, green: 0.133, blue: 0.118, alpha: 1.0)  // #25221E
    )

    static let hairline = Color(
        light: UIColor(red: 0.898, green: 0.875, blue: 0.835, alpha: 1.0), // #E5DFD5
        dark:  UIColor(red: 0.184, green: 0.169, blue: 0.145, alpha: 1.0)  // #2F2B25
    )

    static let ink = Color(
        light: UIColor(red: 0.110, green: 0.098, blue: 0.090, alpha: 1.0), // #1C1917
        dark:  UIColor(red: 0.961, green: 0.949, blue: 0.925, alpha: 1.0)  // #F5F2EC
    )

    static let inkSecondary = Color(
        light: UIColor(red: 0.341, green: 0.325, blue: 0.306, alpha: 1.0), // #57534E
        dark:  UIColor(red: 0.761, green: 0.733, blue: 0.690, alpha: 1.0)  // #C2BBB0
    )

    static let inkMuted = Color(
        light: UIColor(red: 0.549, green: 0.522, blue: 0.482, alpha: 1.0), // #8C857B
        dark:  UIColor(red: 0.541, green: 0.510, blue: 0.463, alpha: 1.0)  // #8A8276
    )

    static let accent = Color(
        light: UIColor(red: 0.706, green: 0.325, blue: 0.035, alpha: 1.0), // #B45309
        dark:  UIColor(red: 0.886, green: 0.616, blue: 0.282, alpha: 1.0)  // #E29D48
    )

    static let accentSoft = Color(
        light: UIColor(red: 0.706, green: 0.325, blue: 0.035, alpha: 0.10),
        dark:  UIColor(red: 0.886, green: 0.616, blue: 0.282, alpha: 0.16)
    )

    static let editorialNavy = Color(
        light: UIColor(red: 0.118, green: 0.227, blue: 0.373, alpha: 1.0), // #1E3A5F
        dark:  UIColor(red: 0.549, green: 0.706, blue: 0.910, alpha: 1.0)  // #8CB4E8
    )

    static let success = Color(
        light: UIColor(red: 0.082, green: 0.502, blue: 0.239, alpha: 1.0),
        dark:  UIColor(red: 0.290, green: 0.871, blue: 0.502, alpha: 1.0)
    )

    static let danger = Color(
        light: UIColor(red: 0.725, green: 0.110, blue: 0.110, alpha: 1.0),
        dark:  UIColor(red: 0.973, green: 0.443, blue: 0.443, alpha: 1.0)
    )

    static let highlightBg = Color(
        light: UIColor(red: 0.996, green: 0.941, blue: 0.541, alpha: 0.45),
        dark:  UIColor(red: 0.886, green: 0.616, blue: 0.282, alpha: 0.18)
    )

    // MARK: - Editorial Typography
    static func serif(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    // MARK: - Global UIKit Appearance Tuning
    static func configureGlobalAppearance() {
        let paperUI = UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.075, green: 0.071, blue: 0.063, alpha: 1.0)
                : UIColor(red: 0.980, green: 0.973, blue: 0.961, alpha: 1.0)
        }
        let surfaceUI = UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.105, green: 0.098, blue: 0.086, alpha: 0.95)
                : UIColor(red: 0.988, green: 0.982, blue: 0.973, alpha: 0.95)
        }
        let inkUI = UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.961, green: 0.949, blue: 0.925, alpha: 1.0)
                : UIColor(red: 0.110, green: 0.098, blue: 0.090, alpha: 1.0)
        }
        let hairlineUI = UIColor { trait in
            trait.userInterfaceStyle == .dark
                ? UIColor(red: 0.184, green: 0.169, blue: 0.145, alpha: 1.0)
                : UIColor(red: 0.898, green: 0.875, blue: 0.835, alpha: 1.0)
        }

        // Navigation Bar
        let navAppearance = UINavigationBarAppearance()
        navAppearance.configureWithOpaqueBackground()
        navAppearance.backgroundColor = paperUI
        navAppearance.shadowColor = hairlineUI
        navAppearance.titleTextAttributes = [
            .foregroundColor: inkUI,
            .font: UIFont.systemFont(ofSize: 16, weight: .semibold)
        ]
        navAppearance.largeTitleTextAttributes = [
            .foregroundColor: inkUI
        ]
        UINavigationBar.appearance().standardAppearance = navAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        UINavigationBar.appearance().compactAppearance = navAppearance

        // Tab Bar
        let tabAppearance = UITabBarAppearance()
        tabAppearance.configureWithOpaqueBackground()
        tabAppearance.backgroundColor = surfaceUI
        tabAppearance.shadowColor = hairlineUI
        UITabBar.appearance().standardAppearance = tabAppearance
        UITabBar.appearance().scrollEdgeAppearance = tabAppearance
    }
}

extension Color {
    init(light: UIColor, dark: UIColor) {
        self.init(UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

enum Haptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

struct ToastMessage: Equatable, Identifiable {
    let id = UUID()
    let icon: String
    let text: String
    let isError: Bool

    init(icon: String = "checkmark.circle.fill", text: String, isError: Bool = false) {
        self.icon = icon
        self.text = text
        self.isError = isError
    }
}

struct EditorialToastView: View {
    let toast: ToastMessage

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(toast.isError ? EditorialTheme.danger : EditorialTheme.accent)
            Text(toast.text)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(EditorialTheme.ink)
                .lineLimit(2)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(
            Capsule()
                .fill(EditorialTheme.surface)
                .shadow(color: Color.black.opacity(0.14), radius: 16, x: 0, y: 6)
        )
        .overlay(
            Capsule()
                .stroke(EditorialTheme.hairline, lineWidth: 0.75)
        )
        .padding(.horizontal, 24)
    }
}

struct EditorialDivider: View {
    var body: some View {
        Rectangle()
            .fill(EditorialTheme.hairline)
            .frame(height: 0.5)
    }
}
