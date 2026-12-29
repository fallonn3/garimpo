import Foundation

/// Uma foto da página, com todos os endereços onde pode estar uma versão maior.
public struct Foto: Identifiable, Equatable, Sendable {
    public var urls: [URL]
    public var largura: Int
    public var altura: Int
    public var pagina: URL?
    public var id: String { urls[0].absoluteString }

    /// A página pode forjar a mensagem: só passam endereços da web e tamanhos possíveis.
    public init?(mensagem m: [String: Any], pagina: URL?) {
        urls = Self.enderecos(m["urls"])
        guard !urls.isEmpty else { return nil }
        func lado(_ v: Any?) -> Int { let n = (v as? Int) ?? 0; return n > 0 && n < 100_000 ? n : 0 }
        largura = lado(m["largura"])
        altura = lado(m["altura"])
        self.pagina = pagina
    }

    static func enderecos(_ v: Any?) -> [URL] {
        (v as? [String] ?? []).prefix(12).compactMap { t in
            guard t.count <= 8192, let u = URL(string: t), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), !(u.host ?? "").isEmpty else { return nil }
            return u
        }
    }

    /// Endereços onde sites conhecidos costumam guardar o original. São palpites: quem chama confere se existem.
    public static func palpites(_ url: URL) -> [URL] {
        let t = url.absoluteString, host = url.host?.lowercased() ?? ""
        var saida: [String] = []
        func troca(_ padrao: String, _ por: String, em texto: String? = nil) {
            let de = texto ?? t
            let novo = de.replacingOccurrences(of: padrao, with: por, options: .regularExpression)
            if novo != de { saida.append(novo) }
        }
        if host.hasSuffix("twimg.com") {
            troca("name=[a-z0-9]+", "name=orig")
        } else if host.hasSuffix("pinimg.com") {
            troca("/(\\d+x\\d*|\\d+x\\d+_RS)/", "/originals/")
        } else if host.hasSuffix("googleusercontent.com") || host.hasSuffix("ggpht.com") {
            troca("=[swh]\\d+[^/]*$", "=s0")
        } else if host.hasSuffix("wikimedia.org") {
            troca("/thumb(/.+)/[^/]+$", "$1")
        } else {
            // WordPress e parecidos: foto-300x200.jpg
            troca("-\\d{2,4}x\\d{2,4}(\\.[a-zA-Z]{3,4})(\\?.*)?$", "$1")
            // ?w=300&h=200&fit=crop: sem os parâmetros de tamanho, vem a inteira
            if var c = URLComponents(url: url, resolvingAgainstBaseURL: false), let q = c.queryItems {
                let tamanho: Set<String> = ["w", "h", "width", "height", "resize", "fit", "crop", "size", "maxwidth", "maxheight", "max-w", "max-h", "dpr", "quality", "q", "sw", "sh"]
                let ficam = q.filter { !tamanho.contains($0.name.lowercased()) }
                if ficam.count < q.count {
                    c.queryItems = ficam.isEmpty ? nil : ficam
                    if let u = c.url { saida.append(u.absoluteString) }
                }
            }
        }
        return saida.compactMap { URL(string: $0) }
    }

    /// Tudo o que vale tentar, sem repetir.
    public var tentativas: [URL] {
        var ja: Set<URL> = []
        return (urls + urls.flatMap(Self.palpites)).filter { ja.insert($0).inserted }
    }
}
