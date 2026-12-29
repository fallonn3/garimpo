import AVFoundation
import Nucleo
import WebKit

/// Baixar com a "cara" da aba: mesmos cookies, mesmo navegador e a página de origem.
extension Aba {
    func pedido(_ url: URL, titulo: String = "", hls: Bool = false, banda: Int? = nil, pagina: URL? = nil, categoria: Categoria? = nil) async -> Pedido {
        let agente = (try? await web?.evaluateJavaScript("navigator.userAgent")) as? String
        let todos = await dono?.dados(privada: privada).httpCookieStore.allCookies() ?? []
        return Pedido(url: url, pagina: pagina ?? self.url, titulo: titulo, hls: hls, banda: banda, categoria: categoria, agente: agente,
                      cookies: todos.filter { Self.serve($0, para: url) })
    }

    /// Só vão os cookies do próprio servidor do arquivo.
    private static func serve(_ c: HTTPCookie, para url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let dominio = c.domain.lowercased()
        if dominio.hasPrefix(".") { return host == dominio.dropFirst() || host.hasSuffix(dominio) }
        return host == dominio
    }

    func baixa(_ url: URL, titulo: String = "", categoria: Categoria? = nil, pagina: URL? = nil) {
        Task {
            Baixador.shared.adiciona(await pedido(url, titulo: titulo, pagina: pagina, categoria: categoria))
            aviso = "Baixando"
        }
    }

    func baixa(_ m: Midia, banda: Int? = nil, mp4: Bool = false) {
        let titulo = m.titulo.isEmpty ? self.titulo : m.titulo
        Task {
            let hls = m.tipo == .hls
            var p = await pedido(m.url, titulo: titulo, hls: hls, banda: banda, pagina: m.pagina, categoria: m.tipo == .audio ? .audio : .video)
            p.mp4 = hls && mp4
            Baixador.shared.adiciona(p)
            aviso = "Baixando"
        }
    }

    func toca(_ m: Midia) {
        Task {
            let p = await pedido(m.url, pagina: m.pagina)
            p.cookies.forEach { HTTPCookieStorage.shared.setCookie($0) }
            Tocador.shared.toca(Baixador.video(m.url, pagina: p.pagina, agente: p.agente), titulo: m.titulo.isEmpty ? nome : m.titulo)
        }
    }

    /// Baixa só a lista (texto pequeno) para mostrar as qualidades.
    func qualidades(_ m: Midia) async throws -> [Qualidade] {
        let p = await pedido(m.url, pagina: m.pagina)
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        p.cookies.forEach { c.httpCookieStorage?.setCookie($0) }
        var r = URLRequest(url: m.url)
        if let a = p.agente { r.setValue(a, forHTTPHeaderField: "User-Agent") }
        if let o = p.pagina { r.setValue(o.absoluteString, forHTTPHeaderField: "Referer") }
        let sessao = URLSession(configuration: c)
        defer { sessao.finishTasksAndInvalidate() }
        let (dados, _) = try await sessao.data(for: r)
        return ListaHLS.qualidades(String(decoding: dados.prefix(2_000_000), as: UTF8.self))
    }

    /// Para o toque num vídeo: o link dele, se existir; senão, o melhor que a página carregou.
    func midias(de t: Toque) -> [Midia] {
        guard t.temVideo else { return [] }
        let uteis = achados.midias.filter { !$0.protegida }
        if let v = t.video, let certa = achados.midias.first(where: { $0.url == v }) { return [certa] }
        return Array(uteis.prefix(4))
    }
}
