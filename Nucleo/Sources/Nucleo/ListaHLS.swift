import Foundation

/// Uma qualidade oferecida por um vídeo HLS.
public struct Qualidade: Identifiable, Equatable, Sendable {
    public var largura: Int
    public var altura: Int
    /// Bits por segundo
    public var banda: Int
    public var id: Int { banda }

    public var nome: String {
        // Vídeo em pé: o "1080p" é o lado menor
        let lado = min(largura, altura)
        return lado > 0 ? "\(lado)p" : "\(max(banda / 1000, 1)) kbps"
    }

    /// Tamanho aproximado, quando se sabe a duração.
    public func bytes(duracao: Double) -> Int64? {
        guard duracao > 0, duracao.isFinite else { return nil }
        return Int64(Double(banda) * duracao / 8)
    }
}

public enum ListaHLS {
    /// Lê as qualidades da lista principal, da melhor para a pior, sem repetir a mesma resolução.
    public static func qualidades(_ texto: String) -> [Qualidade] {
        var achadas: [Qualidade] = []
        for linha in texto.split(whereSeparator: \.isNewline) where linha.hasPrefix("#EXT-X-STREAM-INF:") {
            let a = atributos(String(linha.dropFirst("#EXT-X-STREAM-INF:".count)))
            guard let banda = a["BANDWIDTH"].flatMap({ Int($0) }), banda > 0 else { continue }
            let lados = (a["RESOLUTION"] ?? "").lowercased().split(separator: "x").compactMap { Int($0) }
            let q = Qualidade(largura: lados.count == 2 ? lados[0] : 0, altura: lados.count == 2 ? lados[1] : 0, banda: banda)
            if let i = achadas.firstIndex(where: { $0.nome == q.nome }) {
                if q.banda > achadas[i].banda { achadas[i] = q }
            } else {
                achadas.append(q)
            }
        }
        return achadas.sorted { ($0.altura * $0.largura, $0.banda) > ($1.altura * $1.largura, $1.banda) }
    }

    /// `A=1,B="x,y"`: a vírgula dentro das aspas não separa.
    static func atributos(_ texto: String) -> [String: String] {
        var saida: [String: String] = [:]
        var nome = "", valor = "", noValor = false, aspas = false
        func guarda() {
            let n = nome.trimmingCharacters(in: .whitespaces)
            if !n.isEmpty { saida[n] = valor }
        }
        for c in texto {
            if c == "\"" { aspas.toggle(); continue }
            if c == "," && !aspas { guarda(); nome = ""; valor = ""; noValor = false; continue }
            if c == "=" && !noValor { noValor = true; continue }
            if noValor { valor.append(c) } else { nome.append(c) }
        }
        guarda()
        return saida
    }
}
