import Foundation

public enum TipoDeMidia: String, Codable, Sendable {
    case video, audio, hls, dash

    public var nome: String {
        switch self {
        case .video: return "Vídeo"
        case .audio: return "Áudio"
        case .hls: return "HLS"
        case .dash: return "DASH"
        }
    }
}

/// Uma mídia que a página carregou ou mostrou.
public struct Midia: Identifiable, Equatable, Sendable {
    public let url: URL
    public var tipo: TipoDeMidia
    public var titulo: String
    /// Página (ou quadro) onde ela foi vista: alguns sites só entregam o arquivo com essa origem.
    public var pagina: URL?
    public var largura: Int
    public var altura: Int
    public var duracao: Double
    /// Lista principal, com todas as qualidades dentro.
    public var principal: Bool
    /// Tem DRM: o app avisa e não tenta baixar.
    public var protegida: Bool
    /// Criptografia simples (AES-128), que o próprio iPhone sabe tocar.
    public var cifrada: Bool
    public var aoVivo: Bool

    public var id: String { url.absoluteString }

    /// Lê a mensagem do script da página. A página pode forjar mensagens, então tudo é conferido aqui.
    public init?(mensagem m: [String: Any]) {
        guard let texto = m["url"] as? String, texto.count <= 8192,
              let url = URL(string: texto), Self.ehWeb(url),
              let tipo = (m["tipo"] as? String).flatMap(TipoDeMidia.init(rawValue:)) else { return nil }
        self.url = url
        self.tipo = tipo
        titulo = String((m["titulo"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        pagina = (m["pagina"] as? String).flatMap { $0.count <= 8192 ? URL(string: $0) : nil }.flatMap { Self.ehWeb($0) ? $0 : nil }
        largura = Self.inteiro(m["largura"])
        altura = Self.inteiro(m["altura"])
        let d = Self.numero(m["duracao"])
        duracao = d.isFinite && d > 0 && d < 1_000_000 ? d : 0
        principal = m["principal"] as? Bool ?? false
        protegida = m["protegida"] as? Bool ?? false
        cifrada = m["cifrada"] as? Bool ?? false
        aoVivo = m["aoVivo"] as? Bool ?? false
    }

    private static func ehWeb(_ url: URL) -> Bool {
        let esquema = url.scheme?.lowercased()
        return (esquema == "http" || esquema == "https") && !(url.host ?? "").isEmpty
    }

    private static func numero(_ valor: Any?) -> Double {
        (valor as? Double) ?? (valor as? Int).map { Double($0) } ?? 0
    }

    private static func inteiro(_ valor: Any?) -> Int {
        let n = numero(valor)
        return n.isFinite && n > 0 && n < 100_000 ? Int(n) : 0
    }

    /// "1920×1080 · 3:05 · ao vivo"
    public var detalhes: String {
        var partes: [String] = []
        if largura > 0 && altura > 0 { partes.append("\(largura)×\(altura)") }
        if duracao > 0 { partes.append(Self.tempo(duracao)) }
        if aoVivo { partes.append("ao vivo") }
        if principal { partes.append("várias qualidades") }
        return partes.joined(separator: " · ")
    }

    public static func tempo(_ segundos: Double) -> String {
        guard segundos.isFinite, segundos >= 0 else { return "" }
        let t = Int(segundos)
        let (h, m, s) = (t / 3600, t / 60 % 60, t % 60)
        let ss = s < 10 ? "0\(s)" : "\(s)"
        guard h > 0 else { return "\(m):\(ss)" }
        return "\(h):\(m < 10 ? "0\(m)" : "\(m)"):\(ss)"
    }
}

/// O que foi achado numa página, sem repetição e com o mais útil em cima.
public struct Achados: Equatable, Sendable {
    public private(set) var midias: [Midia] = []
    /// A página monta o vídeo por conta própria (endereço "blob:").
    public var montadoPelaPagina = false
    /// A página usou DRM em algum vídeo.
    public var temProtecao = false

    public static let limite = 150

    public init() {}

    public var vazio: Bool { midias.isEmpty && !montadoPelaPagina && !temProtecao }

    public mutating func junta(_ nova: Midia) {
        if nova.protegida { temProtecao = true }
        if let i = midias.firstIndex(where: { $0.id == nova.id }) {
            // Mesma mídia vista de novo: só completa o que faltava
            var m = midias[i]
            if m.titulo.isEmpty { m.titulo = nova.titulo }
            if nova.largura > 0 { m.largura = nova.largura; m.altura = nova.altura }
            if nova.duracao > 0 { m.duracao = nova.duracao }
            m.principal = m.principal || nova.principal
            m.protegida = m.protegida || nova.protegida
            m.cifrada = m.cifrada || nova.cifrada
            m.aoVivo = m.aoVivo || nova.aoVivo
            midias[i] = m
        } else {
            guard midias.count < Self.limite else { return }
            midias.append(nova)
        }
        // Ordem estável: empate mantém a ordem em que apareceram
        midias = midias.enumerated()
            .sorted { ($0.element.peso, $0.offset) < ($1.element.peso, $1.offset) }
            .map(\.element)
    }
}

extension Midia {
    /// Menor aparece primeiro.
    var peso: Int {
        if protegida { return 9 }
        switch tipo {
        case .hls, .dash: return principal ? 0 : 2
        case .video: return 1
        case .audio: return 3
        }
    }
}
