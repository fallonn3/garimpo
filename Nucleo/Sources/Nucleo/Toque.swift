import Foundation

/// O que estava embaixo do dedo quando a pessoa tocou e segurou.
public struct Toque: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public var temVideo: Bool
    public var video: URL?
    /// O vídeo vem de dentro da página: o endereço dele não serve
    public var montado: Bool
    /// Última transmissão que a página pediu
    public var lista: URL?
    public var imagem: URL?
    /// Endereços onde pode haver uma versão maior da foto
    public var versoes: [URL]
    /// Foto sem endereço: vem o próprio conteúdo (data:)
    public var dados: String?
    /// Lugar na tela, para recortar quando não houver arquivo
    public var quadro: [Double]?
    /// Veio da mira: vale até sem nada embaixo
    public var mira: Bool
    public var link: URL?
    public var texto: String
    public var pagina: URL?

    /// A página pode forjar a mensagem: só passam endereços da web.
    public init?(mensagem m: [String: Any]) {
        func web(_ chave: String) -> URL? {
            guard let t = m[chave] as? String, t.count <= 8192, let u = URL(string: t),
                  ["http", "https"].contains(u.scheme?.lowercased() ?? ""), !(u.host ?? "").isEmpty else { return nil }
            return u
        }
        temVideo = m["temVideo"] as? Bool ?? false
        video = web("video")
        montado = m["montado"] as? Bool ?? false
        lista = web("lista")
        imagem = web("imagem")
        versoes = Foto.enderecos(m["imagens"])
        dados = (m["dados"] as? String).flatMap { $0.hasPrefix("data:image/") && $0.count < 60_000_000 ? $0 : nil }
        mira = m["mira"] as? Bool ?? false
        let q = (m["quadro"] as? [Any] ?? []).compactMap { ($0 as? Double) ?? ($0 as? Int).map(Double.init) }
        quadro = q.count == 4 && q.allSatisfy { $0.isFinite && abs($0) < 100_000 } ? q : nil
        link = web("link")
        pagina = web("pagina")
        texto = String((m["texto"] as? String ?? "").prefix(200))
        if !temVideo && imagem == nil && link == nil && dados == nil && !mira { return nil }
    }
}
