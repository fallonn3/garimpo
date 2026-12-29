import Foundation

/// Regra no formato que o WebKit entende.
public struct RegraDeBloqueio: Codable, Equatable, Sendable {
    public struct Gatilho: Codable, Equatable, Sendable {
        public var filtro: String
        public var maiusculas: Bool?
        public var tipos: [String]?
        public var carga: [String]?
        public var soEm: [String]?
        public var menosEm: [String]?
        enum CodingKeys: String, CodingKey {
            case filtro = "url-filter", maiusculas = "url-filter-is-case-sensitive", tipos = "resource-type"
            case carga = "load-type", soEm = "if-domain", menosEm = "unless-domain"
        }
        public init(_ filtro: String) { self.filtro = filtro }
    }
    public struct Acao: Codable, Equatable, Sendable {
        public var type: String
        public var selector: String?
    }
    public var trigger: Gatilho
    public var action: Acao
}

/// Traduz listas públicas de bloqueio (formato do Adblock) para o formato do WebKit.
/// O que o iPhone não sabe fazer é deixado de lado, sem quebrar o resto.
public enum Filtros {
    public static func converte(_ texto: String) -> (bloqueia: [RegraDeBloqueio], libera: [RegraDeBloqueio]) {
        var bloqueia: [RegraDeBloqueio] = [], libera: [RegraDeBloqueio] = [], esconde: [(String, [String])] = []
        var foraDe: [String: [String]] = [:]
        for bruta in texto.split(whereSeparator: \.isNewline) {
            let l = bruta.trimmingCharacters(in: .whitespaces)
            if l.isEmpty || l.hasPrefix("!") || l.hasPrefix("[") { continue }
            // Avançadas (scripts e seletores próprios das extensões): o WebKit não tem
            if l.contains("#?#") || l.contains("#$#") || l.contains("#%#") || l.contains("##+js") || l.contains("##^") { continue }
            if let r = l.range(of: "#@#") {
                foraDe[String(l[r.upperBound...]), default: []] += lista(l[..<r.lowerBound], ",")
            } else if let r = l.range(of: "##") {
                esconde.append((String(l[r.upperBound...]), lista(l[..<r.lowerBound], ",")))
            } else if l.hasPrefix("@@") {
                if let g = gatilho(String(l.dropFirst(2))) { libera.append(RegraDeBloqueio(trigger: g, action: .init(type: "ignore-previous-rules"))) }
            } else if let g = gatilho(l) {
                bloqueia.append(RegraDeBloqueio(trigger: g, action: .init(type: "block")))
            }
        }
        for (seletor, dominios) in esconde {
            if seletor.isEmpty || !seletor.allSatisfy(\.isASCII) || [":has-text", ":-abp", ":xpath", ":matches", ":upward", ":remove", ":style", ":contains"].contains(where: seletor.contains) { continue }
            var g = RegraDeBloqueio.Gatilho(".*")
            let sim = dominios.filter { !$0.hasPrefix("~") }, nao = dominios.filter { $0.hasPrefix("~") }.map { String($0.dropFirst()) } + (foraDe[seletor] ?? [])
            if !sim.isEmpty {
                let ficam = sim.filter { !nao.contains($0) }
                guard let d = sufixos(ficam), !d.isEmpty else { continue }
                g.soEm = d
            } else if !nao.isEmpty {
                guard let d = sufixos(nao) else { continue }
                g.menosEm = d
            }
            bloqueia.append(RegraDeBloqueio(trigger: g, action: .init(type: "css-display-none", selector: seletor)))
        }
        return (bloqueia, libera)
    }

    private static func lista<S: StringProtocol>(_ t: S, _ separa: Character) -> [String] {
        t.split(separator: separa).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
    }

    /// "*site.com" vale para o site e os subdomínios. Curinga no fim ("google.*") o WebKit não aceita.
    private static func sufixos(_ d: [String]) -> [String]? {
        d.allSatisfy { !$0.contains("*") && !$0.contains("/") && $0.allSatisfy(\.isASCII) } ? d.map { "*" + $0 } : nil
    }

    private static let tipos = ["script": "script", "image": "image", "stylesheet": "style-sheet", "font": "font", "media": "media",
                                "xmlhttprequest": "fetch", "xhr": "fetch", "websocket": "websocket", "ping": "ping", "other": "other", "subdocument": "document", "popup": "popup"]

    static func gatilho(_ linha: String) -> RegraDeBloqueio.Gatilho? {
        var padrao = linha, opcoes = ""
        if let i = linha.lastIndex(of: "$"), i != linha.startIndex {
            padrao = String(linha[..<i])
            opcoes = String(linha[linha.index(after: i)...])
        }
        guard let filtro = regex(padrao) else { return nil }
        var g = RegraDeBloqueio.Gatilho(filtro)
        var sim: [String] = [], nao: [String] = []
        for o in opcoes.split(separator: ",").map(String.init) {
            switch o {
            case "third-party", "3p": g.carga = ["third-party"]
            case "~third-party", "1p": g.carga = ["first-party"]
            case "match-case": g.maiusculas = true
            case "important": break
            default:
                if let t = tipos[o] { sim.append(t); continue }
                if o.hasPrefix("~"), let t = tipos[String(o.dropFirst())] { nao.append(t); continue }
                guard o.hasPrefix("domain=") else { return nil }
                let d = lista(o.dropFirst(7), "|")
                let fora = d.filter { $0.hasPrefix("~") }.map { String($0.dropFirst()) }, dentro = d.filter { !$0.hasPrefix("~") }
                if !dentro.isEmpty {
                    guard fora.isEmpty, let s = sufixos(dentro) else { return nil }
                    g.soEm = s
                } else {
                    guard let s = sufixos(fora) else { return nil }
                    g.menosEm = s
                }
            }
        }
        if !sim.isEmpty { g.tipos = Array(Set(sim)).sorted() } else if !nao.isEmpty {
            // Documento fica de fora: uma regra larga não pode impedir a página de abrir
            g.tipos = ["fetch", "font", "image", "media", "other", "ping", "script", "style-sheet", "websocket"].filter { !nao.contains($0) }
        }
        return g
    }

    static func regex(_ padrao: String) -> String? {
        var p = Substring(padrao), saida = "", fim = ""
        guard p.count >= 3, p.allSatisfy(\.isASCII), !(p.hasPrefix("/") && p.hasSuffix("/")) else { return nil }
        if p.hasPrefix("||") { p = p.dropFirst(2); saida = "^[^:]+://+([^:/]+\\.)?" } else if p.hasPrefix("|") { p = p.dropFirst(); saida = "^" }
        if p.hasSuffix("|") { p = p.dropLast(); fim = "$" }
        while p.hasPrefix("*") { p = p.dropFirst() }
        while p.hasSuffix("*") { p = p.dropLast() }
        guard !p.isEmpty, p != "^" else { return nil }
        for c in p {
            switch c {
            case "*": saida += ".*"
            case "^": saida += "[^a-z0-9_.%-]"
            case ".", "+", "?", "$", "{", "}", "(", ")", "[", "]", "|", "\\": saida += "\\" + String(c)
            default: saida.append(c)
            }
        }
        return saida + fim
    }

    /// Listas e pedaços de vídeo nunca são barrados: sem eles a transmissão fica carregando para sempre.
    public static let videoLivre: [RegraDeBloqueio] = ["\\.m3u8", "\\.mpd", "\\.m4s", "\\.ts$", "\\.ts\\?"].map {
        RegraDeBloqueio(trigger: .init($0), action: .init(type: "ignore-previous-rules"))
    }

    /// Corta em blocos que o WebKit aceita. As liberações vão em todos: elas só valem dentro da própria lista.
    public static func blocos(_ b: [RegraDeBloqueio], libera: [RegraDeBloqueio], tamanho: Int = 25_000) -> [[RegraDeBloqueio]] {
        stride(from: 0, to: b.count, by: tamanho).map { Array(b[$0..<min($0 + tamanho, b.count)]) + libera }
    }
}
