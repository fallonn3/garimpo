import Foundation

/// Uma qualidade oferecida por um vídeo HLS.
public struct Qualidade: Identifiable, Equatable, Sendable {
    public var largura: Int
    public var altura: Int
    /// Bits por segundo
    public var banda: Int
    /// Lista de pedaços desta qualidade
    public var lista: URL?
    /// Som separado, quando o site divide
    public var audio: URL?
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
    public static func qualidades(_ texto: String, base: URL? = nil) -> [Qualidade] {
        let linhas = texto.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        // Faixas de som separadas, por grupo; a marcada como padrão ganha
        var sons: [String: URL] = [:]
        for l in linhas where l.hasPrefix("#EXT-X-MEDIA:") {
            let a = atributos(String(l.dropFirst("#EXT-X-MEDIA:".count)))
            guard a["TYPE"] == "AUDIO", let g = a["GROUP-ID"], let u = a["URI"].flatMap({ URL(string: $0, relativeTo: base)?.absoluteURL }) else { continue }
            if sons[g] == nil || a["DEFAULT"] == "YES" { sons[g] = u }
        }
        var achadas: [Qualidade] = []
        for (n, l) in linhas.enumerated() where l.hasPrefix("#EXT-X-STREAM-INF:") {
            let a = atributos(String(l.dropFirst("#EXT-X-STREAM-INF:".count)))
            guard let banda = a["BANDWIDTH"].flatMap({ Int($0) }), banda > 0 else { continue }
            let lados = (a["RESOLUTION"] ?? "").lowercased().split(separator: "x").compactMap { Int($0) }
            let destino = linhas[(n + 1)...].first { !$0.hasPrefix("#") && !$0.isEmpty }
            let q = Qualidade(largura: lados.count == 2 ? lados[0] : 0, altura: lados.count == 2 ? lados[1] : 0, banda: banda,
                              lista: destino.flatMap { URL(string: $0, relativeTo: base)?.absoluteURL }, audio: a["AUDIO"].flatMap { sons[$0] })
            if let i = achadas.firstIndex(where: { $0.nome == q.nome }) {
                if q.banda > achadas[i].banda { achadas[i] = q }
            } else {
                achadas.append(q)
            }
        }
        return achadas.sorted { ($0.altura * $0.largura, $0.banda) > ($1.altura * $1.largura, $1.banda) }
    }

    /// Os pedaços de uma qualidade, na ordem.
    public static func pedacos(_ texto: String, base: URL) -> ListaDePedacos {
        var saida = ListaDePedacos()
        var duracao = 0.0, faixa: (Int, Int)?, quebra = false, inicio: Pedaco?
        var fimAnterior: [URL: Int] = [:]
        // "tamanho@começo"; sem o começo, continua de onde o anterior parou
        func leFaixa(_ t: String) -> (Int?, Int)? {
            let p = t.split(separator: "@").compactMap { Int($0) }
            return p.isEmpty ? nil : (p.count > 1 ? p[1] : nil, p[0])
        }
        var faixaCrua: (Int?, Int)?
        for bruta in texto.split(whereSeparator: \.isNewline) {
            let l = bruta.trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("#EXTINF:") {
                duracao = Double(l.dropFirst(8).split(separator: ",").first ?? "") ?? 0
            } else if l.hasPrefix("#EXT-X-BYTERANGE:") {
                faixaCrua = leFaixa(String(l.dropFirst(17)))
            } else if l == "#EXT-X-DISCONTINUITY" {
                quebra = true
            } else if l.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                saida.sequencia = Int(l.dropFirst(22).trimmingCharacters(in: .whitespaces)) ?? 0
            } else if l.hasPrefix("#EXT-X-TARGETDURATION:") {
                saida.alvo = min(max(Double(l.dropFirst(22).trimmingCharacters(in: .whitespaces)) ?? 4, 1), 30)
            } else if l == "#EXT-X-ENDLIST" {
                saida.completa = true
            } else if l.hasPrefix("#EXT-X-KEY:") {
                if atributos(String(l.dropFirst(11)))["METHOD"] != "NONE" { saida.cifrada = true }
            } else if l.hasPrefix("#EXT-X-MAP:") {
                let a = atributos(String(l.dropFirst(11)))
                guard let u = a["URI"].flatMap({ URL(string: $0, relativeTo: base)?.absoluteURL }) else { continue }
                let f = a["BYTERANGE"].flatMap(leFaixa).map { ($0.0 ?? 0, $0.1) }
                inicio = Pedaco(url: u, comeco: f?.0, tamanho: f?.1, duracao: 0, quebra: false)
                saida.pedacos.append(inicio!)
                saida.fmp4 = true
            } else if !l.isEmpty && !l.hasPrefix("#"), let u = URL(string: l, relativeTo: base)?.absoluteURL {
                if let f = faixaCrua { faixa = (f.0 ?? fimAnterior[u] ?? 0, f.1) }
                if let f = faixa { fimAnterior[u] = f.0 + f.1 }
                saida.pedacos.append(Pedaco(url: u, comeco: faixa?.0, tamanho: faixa?.1, duracao: duracao, quebra: quebra))
                saida.duracao += duracao
                (duracao, faixa, faixaCrua, quebra) = (0, nil, nil, false)
            }
        }
        return saida
    }

    /// Lista que não serve fora do site: todos os pedaços apontam para o mesmo arquivo de fachada,
    /// ou uma live que vem com fim (um anúncio no lugar dela).
    public static func fachada(_ texto: String, base: URL, aoVivo: Bool) -> Bool {
        let l = pedacos(texto, base: base)
        if aoVivo && l.completa { return true }
        let videos = l.pedacos.filter { $0.duracao > 0 }
        return videos.count > 1 && videos.allSatisfy { $0.url == videos[0].url && $0.tamanho == nil }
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

/// Um pedaço do vídeo (ou o cabeçalho, no formato novo).
public struct Pedaco: Equatable, Sendable {
    public var url: URL
    public var comeco: Int?
    public var tamanho: Int?
    public var duracao: Double
    /// Aqui o relógio do vídeo recomeça
    public var quebra: Bool
}

public struct ListaDePedacos: Equatable, Sendable {
    public var pedacos: [Pedaco] = []
    public var duracao = 0.0
    public var fmp4 = false
    public var cifrada = false
    /// Número do primeiro pedaço e duração máxima deles: guiam a gravação ao vivo
    public var sequencia = 0
    public var alvo = 4.0
    /// Falso = ainda ao vivo
    public var completa = false
    public init() {}
}
