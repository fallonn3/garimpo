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
    /// Imagem de capa que o site deu ao vídeo
    public var capa: URL?
    /// Endereços das qualidades desta lista: são a mesma mídia, não outras
    public var filhas: [String]
    /// Pedida pelo código do site: pode ser só um pedaço do vídeo
    public var buscada: Bool
    /// Achada escrita na página, sem ninguém ter tocado
    public var suposta: Bool
    /// Clipe de "carregando" que o site toca enquanto o vídeo de verdade não chega
    public var espera: Bool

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
        capa = (m["capa"] as? String).flatMap { $0.count <= 8192 ? URL(string: $0) : nil }.flatMap { Self.ehWeb($0) ? $0 : nil }
        filhas = (m["filhas"] as? [String] ?? []).prefix(60).filter { $0.count <= 8192 }
        buscada = m["buscada"] as? Bool ?? false
        suposta = m["suposta"] as? Bool ?? false
        espera = m["espera"] as? Bool ?? false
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
    /// Transmissão que chega direto na página (WebRTC), sem link.
    public var direta = false
    /// Endereço de uma qualidade -> lista principal dela
    private var donas: [String: String] = [:]

    public static let limite = 150

    public init() {}

    public var vazio: Bool { midias.isEmpty && !montadoPelaPagina && !temProtecao && !direta }

    public mutating func junta(_ nova: Midia) {
        if nova.protegida { temProtecao = true }
        // Uma qualidade de uma lista já conhecida: só conta o que ela revela (ao vivo, duração…)
        if let d = dona(nova.id), d != nova.id, let i = midias.firstIndex(where: { $0.id == d }) {
            midias[i].herda(nova)
            ordena()
            return
        }
        if let i = midias.firstIndex(where: { $0.id == nova.id }) {
            // Mesma mídia vista de novo: só completa o que faltava
            var m = midias[i]
            // Link disfarçado: parecia arquivo comum e depois se viu que é transmissão
            if m.tipo == .video || m.tipo == .audio, nova.tipo == .hls || nova.tipo == .dash { m.tipo = nova.tipo }
            if m.titulo.isEmpty { m.titulo = nova.titulo }
            if nova.largura > 0 { m.largura = nova.largura; m.altura = nova.altura }
            if nova.duracao > 0 { m.duracao = nova.duracao }
            m.principal = m.principal || nova.principal
            m.protegida = m.protegida || nova.protegida
            m.cifrada = m.cifrada || nova.cifrada
            m.aoVivo = m.aoVivo || nova.aoVivo
            m.capa = m.capa ?? nova.capa
            if !nova.filhas.isEmpty { m.filhas = nova.filhas }
            m.buscada = m.buscada && nova.buscada
            m.suposta = m.suposta && nova.suposta
            midias[i] = m
        } else {
            guard midias.count < Self.limite else { return }
            // Lista nova na frente: o site pode trocar de canal ou tocar propaganda antes
            if nova.tipo == .hls || nova.tipo == .dash { midias.insert(nova, at: 0) } else { midias.append(nova) }
        }
        if donas.count < 5000 {
            for f in nova.filhas where f != nova.id {
                donas[f] = nova.id
                if let i = midias.firstIndex(where: { $0.id != nova.id && Self.mesma(filha: f, pedida: $0.id) }), let d = midias.firstIndex(where: { $0.id == nova.id }) {
                    let filha = midias[i]
                    midias[d].herda(filha)
                    midias.remove(at: i)
                }
            }
        }
        ordena()
    }

    private func dona(_ id: String) -> String? {
        donas[id] ?? donas.first { Self.mesma(filha: $0.key, pedida: id) }?.value
    }

    /// Alguns players acrescentam coisas ao endereço que estava na lista principal: continua sendo a mesma qualidade.
    /// O que já estava lá precisa estar igual, senão pode ser outro vídeo no mesmo caminho.
    static func mesma(filha: String, pedida: String) -> Bool {
        if filha == pedida { return true }
        let f = filha.split(separator: "?", maxSplits: 1), p = pedida.split(separator: "?", maxSplits: 1)
        guard let a = f.first, a == p.first else { return false }
        let tem = Set(p.count > 1 ? p[1].split(separator: "&") : [])
        return (f.count > 1 ? f[1].split(separator: "&") : []).allSatisfy(tem.contains)
    }

    private mutating func ordena() {
        // Ordem estável: empate mantém a ordem em que apareceram
        midias = midias.enumerated()
            .sorted { ($0.element.peso, $0.offset) < ($1.element.peso, $1.offset) }
            .map(\.element)
    }

    /// O que o iPhone descobriu ao abrir o link.
    public mutating func confirma(_ id: String, aoVivo: Bool, largura: Int, altura: Int, duracao: Double) {
        guard let i = midias.firstIndex(where: { $0.id == id }) else { return }
        if aoVivo { midias[i].aoVivo = true; midias[i].duracao = 0 }
        if largura > 0 && midias[i].largura == 0 { midias[i].largura = largura; midias[i].altura = altura }
        if duracao > 0 && midias[i].duracao == 0 { midias[i].duracao = duracao }
        if aoVivo || duracao > 0 { midias[i].suposta = false }
        ordena()
    }

    /// O que vale mostrar primeiro. O resto são clipes curtos, pedaços e links não confirmados.
    public var principais: [Midia] {
        let bons = midias.filter { $0.peso < 4 || $0.protegida }
        return bons.contains { !$0.protegida } ? bons : midias.filter { !$0.espera }
    }

    public var resto: [Midia] {
        let p = Set(principais.map(\.id))
        return midias.filter { !p.contains($0.id) }
    }

    /// Mídia do endereço; se for uma qualidade, devolve a lista principal.
    public func acha(_ url: URL?) -> Midia? {
        guard let u = url?.absoluteString else { return nil }
        return midias.first { $0.id == (dona(u) ?? u) } ?? midias.first { $0.id == u }
    }

    /// Para o toque num vídeo. `lista` é a última transmissão que aquela parte da página pediu.
    public func para(video: URL?, lista: URL?) -> [Midia] {
        let l = acha(lista)
        var v = acha(video)
        // "Carregando" nunca é o que a pessoa quer; clipe curto numa página de transmissão direta, também não
        if let c = v, c.espera || direta && c.peso == 4 { v = nil }
        // Clipe curto junto de uma transmissão costuma ser só um tapa-buraco do site
        if let v, v.tipo == .hls || l == nil || v.peso < 4 && !(l?.aoVivo ?? false) { return [v] }
        if let l, !l.protegida { return [l] + (v.map { [$0] } ?? []) }
        if let v { return [v] }
        // Transmissão direta: o link de outro vídeo da página enganaria
        return direta ? [] : Array(principais.filter { !$0.protegida }.prefix(4))
    }
}

extension Midia {
    /// Menor aparece primeiro.
    var peso: Int {
        if protegida { return 9 }
        if espera { return 7 }
        if suposta { return 5 }
        if buscada { return 6 }
        switch tipo {
        case .hls: return principal || aoVivo ? 0 : 2
        case .dash: return 3
        case .video: return duracao > 0 && duracao < 10 ? 4 : 1
        case .audio: return 3
        }
    }

    mutating func herda(_ f: Midia) {
        aoVivo = aoVivo || f.aoVivo
        cifrada = cifrada || f.cifrada
        protegida = protegida || f.protegida
        suposta = false
        capa = capa ?? f.capa
        if duracao == 0 && !aoVivo { duracao = f.duracao }
        if titulo.isEmpty { titulo = f.titulo }
    }
}
