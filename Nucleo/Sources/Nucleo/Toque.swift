import Foundation

/// O que estava embaixo do dedo quando a pessoa tocou e segurou.
public struct Toque: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public var temVideo: Bool
    public var video: URL?
    public var imagem: URL?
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
        imagem = web("imagem")
        link = web("link")
        pagina = web("pagina")
        texto = String((m["texto"] as? String ?? "").prefix(200))
        if !temVideo && imagem == nil && link == nil { return nil }
    }
}
