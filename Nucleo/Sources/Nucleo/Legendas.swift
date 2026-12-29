import Foundation

public struct Legenda: Equatable, Sendable {
    public var de: Double
    public var ate: Double
    public var texto: String
}

/// Lê legendas .srt e .vtt.
public enum Legendas {
    public static func le(_ dados: Data) -> [Legenda] {
        // Muita legenda antiga em português vem em Latin-1
        le(String(data: dados, encoding: .utf8) ?? String(data: dados, encoding: .isoLatin1) ?? "")
    }

    public static func le(_ texto: String) -> [Legenda] {
        var saida: [Legenda] = [], atual: Legenda?
        let linhas = texto.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        func fecha() {
            if var a = atual { a.texto = a.texto.trimmingCharacters(in: .whitespacesAndNewlines); if !a.texto.isEmpty { saida.append(a) } }
            atual = nil
        }
        for l in linhas {
            if let r = l.range(of: "-->") {
                fecha()
                if let de = tempo(l[..<r.lowerBound]), let ate = tempo(l[r.upperBound...]) { atual = Legenda(de: de, ate: ate, texto: "") }
            } else if l.trimmingCharacters(in: .whitespaces).isEmpty {
                fecha()
            } else if atual != nil {
                atual!.texto += semMarcas(l) + "\n"
            }
        }
        fecha()
        return saida.sorted { $0.de < $1.de }
    }

    public static func agora(_ l: [Legenda], _ t: Double) -> String {
        l.filter { $0.de <= t && t < $0.ate }.map(\.texto).joined(separator: "\n")
    }

    static func tempo<S: StringProtocol>(_ t: S) -> Double? {
        guard let primeiro = t.split(separator: " ").first else { return nil }
        let p = primeiro.replacingOccurrences(of: ",", with: ".").split(separator: ":").map { Double($0) }
        guard (2...3).contains(p.count), !p.contains(where: { $0 == nil }) else { return nil }
        return p.reduce(0) { $0 * 60 + $1! }
    }

    private static func semMarcas(_ l: String) -> String {
        l.replacingOccurrences(of: "<[^>]*>|\\{\\\\[^}]*\\}", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&amp;", with: "&")
    }
}
