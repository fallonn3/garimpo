import SwiftUI
import UIKit

/// Cores do Garimpo: noite de rio com brilho de ouro. O escuro é o principal; o claro acompanha o iPhone.
enum Cores {
    static let fundo = cor(claro: 0xF4F2EC, escuro: 0x0B1214)
    static let cartao = cor(claro: 0xFFFFFF, escuro: 0x152023)
    static let campo = cor(claro: 0xE7E4DA, escuro: 0x1D2B2F)
    static let texto = cor(claro: 0x152023, escuro: 0xF1EFE8)
    static let apagado = cor(claro: 0x5B6669, escuro: 0x93A3A7)
    /// No claro o ouro é mais fechado, para dar leitura
    static let ouro = cor(claro: 0x8A5E00, escuro: 0xF2C14E)
    static let privado = cor(claro: 0x5B45C9, escuro: 0xA99BFF)
    static let alerta = cor(claro: 0xB3361E, escuro: 0xFF8A70)

    static func destaque(_ privada: Bool) -> Color { privada ? privado : ouro }

    private static func cor(claro: UInt32, escuro: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? rgb(escuro) : rgb(claro) })
    }

    private static func rgb(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

extension Animation {
    /// A mesma mola em todo o app
    static let garimpo = Animation.spring(response: 0.34, dampingFraction: 0.86)
}

extension View {
    /// Vidro das barras: o do iOS 26 quando existe; antes dele, um fosco parecido.
    @ViewBuilder func vidro<S: Shape>(_ forma: S) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.tint(Cores.cartao.opacity(0.6)), in: forma)
        } else {
            background { forma.fill(Cores.cartao.opacity(0.6)).background(.regularMaterial, in: forma).shadow(color: .black.opacity(0.14), radius: 10, y: 3) }
                .overlay(forma.stroke(Cores.texto.opacity(0.09), lineWidth: 1))
        }
    }
}

extension UIColor {
    /// Escura o bastante para letra branca em cima
    var escura: Bool {
        var (r, g, b, a) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return false }
        return 0.299 * r + 0.587 * g + 0.114 * b < 0.5
    }
}

/// Afunda de leve ao tocar.
struct BotaoVivo: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.garimpo, value: configuration.isPressed)
    }
}
