import Foundation

/// Buscadores que a pessoa pode escolher nos Ajustes.
public enum Buscador: String, CaseIterable, Identifiable, Sendable {
    case google, duckduckgo, bing

    public var id: String { rawValue }

    public var nome: String {
        switch self {
        case .google: return "Google"
        case .duckduckgo: return "DuckDuckGo"
        case .bing: return "Bing"
        }
    }

    private var base: String {
        switch self {
        case .google: return "https://www.google.com/search"
        case .duckduckgo: return "https://duckduckgo.com/"
        case .bing: return "https://www.bing.com/search"
        }
    }

    public func busca(_ termo: String) -> URL? {
        guard var partes = URLComponents(string: base) else { return nil }
        partes.queryItems = [URLQueryItem(name: "q", value: termo)]
        // URLComponents deixa o "+" como está, e o buscador leria como espaço ("c++" viraria "c")
        partes.percentEncodedQuery = partes.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return partes.url
    }
}

/// Decide se o que foi digitado é um endereço ou uma busca.
public enum Endereco {
    public static func resolve(_ digitado: String, buscador: Buscador) -> URL? {
        let texto = digitado.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texto.isEmpty else { return nil }
        return comoSite(texto) ?? buscador.busca(texto)
    }

    /// Nome curto do site para a barra: "www.exemplo.com/abc" vira "exemplo.com".
    public static func siteCurto(_ url: URL?) -> String {
        guard let host = url?.host, !host.isEmpty else { return url?.absoluteString ?? "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    static func comoSite(_ texto: String) -> URL? {
        guard texto.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }

        // Já veio com http:// ou https://
        let minusculo = texto.lowercased()
        if minusculo.hasPrefix("http://") || minusculo.hasPrefix("https://") {
            guard let url = URL(string: texto), let host = url.host, !host.isEmpty else { return nil }
            return url
        }

        // Separa o host do resto: "site.com:8080/caminho?x#y"
        let fimDoHost = texto.firstIndex { "/?#".contains($0) } ?? texto.endIndex
        let hostEPorta = String(texto[..<fimDoHost])
        // "@" é e-mail, não site
        guard !hostEPorta.isEmpty, !hostEPorta.contains("@") else { return nil }

        let partes = hostEPorta.split(separator: ":", omittingEmptySubsequences: false)
        guard partes.count <= 2 else { return nil }
        if partes.count == 2 {
            guard let porta = Int(partes[1]), (1...65535).contains(porta) else { return nil }
        }
        let host = String(partes[0]).lowercased()

        if host == "localhost" || ehIPv4(host) {
            // Aparelhos da rede de casa (roteador, TV) quase nunca têm HTTPS
            return URL(string: "http://" + texto)
        }
        return pareceDominio(host) ? URL(string: "https://" + texto) : nil
    }

    static func ehIPv4(_ host: String) -> Bool {
        let blocos = host.split(separator: ".", omittingEmptySubsequences: false)
        return blocos.count == 4 && blocos.allSatisfy { bloco in
            guard !bloco.isEmpty, bloco.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(bloco) else { return false }
            return n <= 255
        }
    }

    static func pareceDominio(_ host: String) -> Bool {
        let rotulos = host.split(separator: ".", omittingEmptySubsequences: false)
        guard rotulos.count >= 2, let ultimo = rotulos.last else { return false }
        // Final só com letras: "3.14" e "versão 2.0" são buscas
        guard ultimo.count >= 2, ultimo.allSatisfy({ $0.isLetter }) || ultimo.hasPrefix("xn--") else { return false }
        return rotulos.allSatisfy { rotulo in
            !rotulo.isEmpty && !rotulo.hasPrefix("-") && !rotulo.hasSuffix("-")
                && rotulo.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        }
    }
}
