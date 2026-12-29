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

    func grava(_ m: Midia) {
        Task {
            var p = await pedido(m.url, titulo: (m.titulo.isEmpty ? titulo : m.titulo) + " ao vivo", hls: true, pagina: m.pagina, categoria: .video)
            p.mp4 = true
            p.vivo = true
            Baixador.shared.adiciona(p)
            aviso = "Gravando. Para terminar: Downloads, botão de parar"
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

    /// Para o toque num vídeo: o link dele, se existir; senão, a transmissão que a página está tocando.
    func midias(de t: Toque) -> [Midia] {
        t.temVideo ? achados.para(video: t.montado ? nil : t.video, lista: t.lista) : []
    }

    /// Espera o painel fechar antes de abrir o player.
    func tocaDepois(_ m: Midia) {
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            toca(m)
        }
    }

    func abreEmOutraAba(_ m: Midia) {
        dono?.nova(privada: privada).abre(m.url, origem: m.pagina)
    }

    /// Copia na hora e depois confere se o link abre sozinho, fora do site.
    func copiaLink(_ m: Midia) {
        UIPasteboard.general.string = m.url.absoluteString
        guard m.tipo == .hls else { aviso = "Link copiado"; return }
        Task {
            let agente = await pedido(m.url).agente
            switch await Self.abreSozinho(m.url, agente: agente, aoVivo: m.aoVivo) {
            case true?: aviso = m.aoVivo ? "Link da transmissão copiado" : "Link do vídeo copiado"
            case false?: aviso = "Link copiado, mas este site só deixa tocar por dentro dele"
            case nil: aviso = "Link copiado"
            }
        }
    }

    /// Sem cookies nem página de origem, como faria outro app. Nulo = não deu para saber.
    private static func abreSozinho(_ url: URL, agente: String?, aoVivo: Bool) async -> Bool? {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 6
        let sessao = URLSession(configuration: c)
        defer { sessao.finishTasksAndInvalidate() }
        func le(_ u: URL) async -> (String, URL)? {
            var r = URLRequest(url: u)
            if let agente { r.setValue(agente, forHTTPHeaderField: "User-Agent") }
            guard let (d, resposta) = try? await sessao.data(for: r) else { return nil }
            return (resposta as? HTTPURLResponse)?.statusCode == 200 ? (String(decoding: d.prefix(2_000_000), as: UTF8.self), resposta.url ?? u) : ("", u)
        }
        guard let (mestre, base) = await le(url) else { return nil }
        guard mestre.contains("#EXTM3U") else { return false }
        guard let filha = ListaHLS.qualidades(mestre, base: base).first?.lista else { return !ListaHLS.fachada(mestre, base: base, aoVivo: aoVivo) }
        return await le(filha).map { $0.0.contains("#EXTM3U") && !ListaHLS.fachada($0.0, base: $0.1, aoVivo: aoVivo) }
    }
}
