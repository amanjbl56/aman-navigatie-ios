import SwiftUI

/// Liquid glass (iOS 26) met nette fallback voor oudere iOS.
struct GlassBackground: ViewModifier {
    var cornerRadius: CGFloat = 28
    var tint: Color? = nil
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(
                tint.map { Glass.regular.tint($0) } ?? .regular,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial,
                            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.7))
                .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
        }
        #else
        content
            .background(.ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
        #endif
    }
}

extension View {
    func glass(cornerRadius: CGFloat = 28, tint: Color? = nil) -> some View {
        modifier(GlassBackground(cornerRadius: cornerRadius, tint: tint))
    }
}

/// Ronde glass-knop zoals Apple Maps (46 pt).
struct GlassCircleButton: View {
    var symbol: String
    var active = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(active ? Color.accentColor : .primary)
                .frame(width: 46, height: 46)
                .glass(cornerRadius: 23)
        }
        .buttonStyle(.plain)
    }
}

/// Gekleurde cirkel met icoon (favorieten/categorieën, 56 pt zoals Apple).
struct IconCircle: View {
    var symbol: String
    var color: Color
    var size: CGFloat = 56
    var body: some View {
        ZStack {
            Circle().fill(color.gradient)
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: color.opacity(0.35), radius: 6, y: 3)
    }
}
