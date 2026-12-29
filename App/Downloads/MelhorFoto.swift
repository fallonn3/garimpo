import ImageIO
import Nucleo
import UIKit

/// Mede as versões de uma foto e fica com a maior.
enum MelhorFoto {
    struct Achada: Sendable { var url: URL; var largura: Int; var altura: Int; var imagem: UIImage? }

    private static let sessao: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 12
        c.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: c)
    }()

    static func carrega(_ u: URL, agente: String?, pagina: URL?) async -> Data? {
        var r = URLRequest(url: u)
        if let agente { r.setValue(agente, forHTTPHeaderField: "User-Agent") }
        if let pagina { r.setValue(pagina.absoluteString, forHTTPHeaderField: "Referer") }
        guard let (d, resposta) = try? await sessao.data(for: r), (resposta as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true else { return nil }
        return d
    }

    /// Lê só o cabeçalho para saber o tamanho, sem abrir a foto inteira.
    static func tamanho(_ d: Data) -> (Int, Int)? {
        guard let f = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(f, 0, nil) as? [CFString: Any],
              let l = p[kCGImagePropertyPixelWidth] as? Int, let a = p[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (l, a)
    }

    static func miniatura(_ d: Data, lado: Int = 400) -> UIImage? {
        guard let f = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: lado]
        return CGImageSourceCreateThumbnailAtIndex(f, 0, o as CFDictionary).map { UIImage(cgImage: $0) }
    }

    static func procura(_ tentativas: [URL], agente: String?, pagina: URL?) async -> Achada? {
        await withTaskGroup(of: (Int, Achada?).self) { g in
            for (n, u) in tentativas.prefix(10).enumerated() {
                g.addTask {
                    guard let d = await carrega(u, agente: agente, pagina: pagina), let t = tamanho(d) else { return (n, nil) }
                    return (n, Achada(url: u, largura: t.0, altura: t.1, imagem: miniatura(d)))
                }
            }
            var todas: [(Int, Achada)] = []
            for await (n, a) in g { if let a { todas.append((n, a)) } }
            // Empate fica com a primeira, que é a que o site mostra
            var maior: Achada?
            for (_, a) in todas.sorted(by: { $0.0 < $1.0 }) where a.largura * a.altura > (maior.map { $0.largura * $0.altura } ?? 0) { maior = a }
            return maior
        }
    }
}
