import Nucleo
import UIKit
import WebKit

/// Recebe os avisos do WebKit e do script de captura e repassa para a aba.
@MainActor
final class Ponte: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private weak var aba: Aba?
    /// Um pedido de abrir outro app por página, para propaganda não encher de janelas
    private var jaPediuApp = false
    /// Só pedido comum (GET) pode ser repetido pelo gerenciador de downloads
    private var pedidoComum = true
    /// Endereço http:// que estamos tentando abrir com HTTPS
    private var tentandoHTTPS: URL?

    init(aba: Aba) {
        self.aba = aba
        super.init()
    }

    // MARK: Script de captura

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let aba, message.webView === aba.web, let corpo = message.body as? [String: Any] else { return }
        // Só o nosso script, que o site não alcança, pode dizer o que foi marcado
        if message.world == .defaultClient {
            if aba.bloqueando, corpo["evento"] as? String == "alvo" { aba.alvo = Alvo(corpo["alvo"]) }
            return
        }
        switch corpo["evento"] as? String {
        case "midia":
            guard let m = Midia(mensagem: corpo) else { return }
            var novos = aba.achados
            novos.junta(m)
            if novos != aba.achados { aba.achados = novos }
        case "toque":
            guard naTela, aba.toque == nil, let t = Toque(mensagem: corpo) else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if !MenuRapido.mostra(t, aba) { aba.toque = t }
        case "fotos":
            aba.recebe(corpo)
        case "gravacao":
            aba.recebeGravacao(corpo)
        case "blob":
            aba.achados.montadoPelaPagina = true
        case "direta":
            aba.achados.direta = true
        case "drm":
            aba.achados.temProtecao = true
        default:
            break
        }
    }

    /// Só no teste: deixa o WebKit abrir o link de live do jeito dele, para comparar.
    private static let linkCru: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.environment["GARIMPO_LINK_CRU"] != nil
        #else
        return false
        #endif
    }()

    // MARK: Navegação

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        jaPediuApp = false
        tentandoHTTPS = nil
        aba?.erro = nil
        aba?.semHTTPS = nil
        aba?.achados = Achados()
        aba?.guardaGravacao()
        aba?.faixaFechada = false
        aba?.bloqueando = false
        aba?.alvo = nil
        aba?.bloqueadosAgora = []
        aba?.fotos = []
        aba?.recolhida = false
        aba?.temLeitura = false
        aba?.traduzida = false
        aba?.aplicaNaPagina()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let aba else { return }
        aba.dono?.salva()
        // Página nova com a mira ligada: ela continua valendo
        if aba.mira { aba.ordena("mira1") }
        if !aba.privada, Preferencias.shared.atual.guardaHistorico, let u = webView.url { Caderno.shared.visitou(u, titulo: aba.nome) }
        Task {
            aba.temLeitura = (try? await aba.chama("return garimpo.temLeitura()")) as? Bool ?? false
            // Um respiro para a página terminar de se desenhar
            try? await Task.sleep(for: .milliseconds(400))
            await aba.fotografa()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        mostra(error, so: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        mostra(error, so: true)
    }

    /// `so`: a página nem começou. Se já tinha começado, melhor deixar o que carregou na tela.
    private func mostra(_ error: Error, so nemComecou: Bool) {
        let e = error as NSError
        // Cancelado por nós ou pela pessoa, e "virou download", não são erros
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" { return }
        guard nemComecou, let aba else { return }
        let falhou = e.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        // Era uma tentativa nossa de usar HTTPS num site que não tem: pergunta antes de abrir sem
        if let t = tentandoHTTPS, falhou?.host == t.host {
            tentandoHTTPS = nil
            aba.semHTTPS = t
            return
        }
        if let falhou { aba.url = falhou }
        aba.erro = e.localizedDescription
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // O iOS matou a página por falta de memória
        webView.reload()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        if aba?.computador ?? false { preferences.preferredContentMode = .desktop }
        return (await decide(navigationAction), preferences)
    }

    private func decide(_ navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        switch url.scheme?.lowercased() {
        case "http", "https":
            if navigationAction.targetFrame?.isMainFrame ?? true { pedidoComum = (navigationAction.request.httpMethod ?? "GET") == "GET" }
            if !navigationAction.shouldPerformDownload {
                return navigationAction.targetFrame?.isMainFrame ?? false ? daPagina(navigationAction, url) : .allow
            }
            await ofereceDownload(url, nome: url.lastPathComponent)
            return .cancel
        case "about", "blob", "data":
            if navigationAction.shouldPerformDownload {
                aba?.aviso = "Este site monta o arquivo na hora, e isso ainda não dá para baixar."
                return .cancel
            }
            return .allow
        default:
            await pedeOutroApp(url, tocou: navigationAction.navigationType == .linkActivated)
            return .cancel
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        // Link de live aberto direto: vai para uma página nossa, em vez da que o WebKit improvisa
        if navigationResponse.isForMainFrame, let url = navigationResponse.response.url, let aba,
           navigationResponse.response.mimeType?.lowercased().contains("mpegurl") ?? false, !Self.linkCru {
            aba.mostraTransmissao(url)
            return .cancel
        }
        let anexo = (navigationResponse.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") ?? false
        if navigationResponse.canShowMIMEType && !anexo { return .allow }
        guard navigationResponse.isForMainFrame, let url = navigationResponse.response.url else { return .cancel }
        await ofereceDownload(url, nome: navigationResponse.response.suggestedFilename ?? url.lastPathComponent)
        return .cancel
    }

    /// Pergunta antes: propaganda também tenta baixar coisas.
    private func ofereceDownload(_ url: URL, nome: String) async {
        guard let aba, naTela else { return }
        guard pedidoComum else {
            aba.aviso = "Este site monta o arquivo na hora, e isso ainda não dá para baixar."
            return
        }
        if await Dialogo.mostra("Baixar arquivo?", "\(nome)\nde \(Endereco.siteCurto(url))", ok: "Baixar", cancelar: true).ok {
            aba.baixa(url)
        }
    }

    /// Regras para a página principal: desvio de propaganda, HTTPS e bloqueio por site.
    private func daPagina(_ acao: WKNavigationAction, _ url: URL) -> WKNavigationActionPolicy {
        guard let aba, let web = aba.web else { return .allow }
        let p = Preferencias.shared.atual
        // Um quadro (quase sempre anúncio) levando a página inteira para outro site.
        // sourceFrame às vezes vem vazio, embora a Apple diga que não: por isso a leitura cuidadosa.
        if p.bloqueiaDesvios, let origem = acao.value(forKey: "sourceFrame") as? WKFrameInfo, !origem.isMainFrame,
           acao.navigationType == .other, !Self.mesmoSite(url.host, web.url?.host) {
            aba.segurado = Segurado(texto: "Desvio bloqueado para \(Endereco.siteCurto(url))", url: url)
            return .cancel
        }
        if url.scheme?.lowercased() == "http", p.avisaSemHTTPS, let host = url.host, !aba.aceitos.contains(host), !Self.daCasa(host), pedidoComum,
           var c = URLComponents(url: url, resolvingAgainstBaseURL: false), c.port == nil {
            if tentandoHTTPS?.host == host {
                // O próprio site voltou para http: insistir viraria um vaivém sem fim
                tentandoHTTPS = nil
                aba.semHTTPS = url
                return .cancel
            }
            c.scheme = "https"
            if let seguro = c.url {
                tentandoHTTPS = url
                web.load(URLRequest(url: seguro))
                return .cancel
            }
        }
        Bloqueador.shared.aplica(web.configuration.userContentController, site: Endereco.siteCurto(url))
        return .allow
    }

    /// Últimos dois nomes iguais (três em "com.br"): perto o bastante para reconhecer o mesmo dono.
    static func mesmoSite(_ a: String?, _ b: String?) -> Bool {
        func base(_ h: String?) -> String {
            let p = (h ?? "").lowercased().split(separator: ".")
            let n = p.count > 2 && p[p.count - 2].count <= 3 && p[p.count - 1].count == 2 ? 3 : 2
            return p.suffix(n).joined(separator: ".")
        }
        return base(a) == base(b)
    }

    /// Roteador, TV e computador da rede de casa não costumam ter HTTPS.
    private static func daCasa(_ h: String) -> Bool {
        h == "localhost" || h.hasSuffix(".local") || h.hasPrefix("127.") || h.hasPrefix("192.168.") || h.hasPrefix("10.") || !h.contains(".")
            || h.range(of: "^172\\.(1[6-9]|2[0-9]|3[01])\\.", options: .regularExpression) != nil
    }

    private func pedeOutroApp(_ url: URL, tocou: Bool) async {
        guard let aba, naTela, tocou || !jaPediuApp else { return }
        jaPediuApp = true
        let site = Endereco.siteCurto(aba.url)
        let r = await Dialogo.mostra("Abrir outro app?", "\(site) quer abrir um link “\(url.scheme ?? "")”.", ok: "Abrir", cancelar: true)
        if r.ok, await !UIApplication.shared.open(url) {
            aba.aviso = "Nenhum app do iPhone abre este link."
        }
    }

    // MARK: Janelas e perguntas do site

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let aba else { return nil }
        let url = navigationAction.request.url
        let p = Preferencias.shared.atual
        // Entrar com Google, Apple e afins abre janela de verdade e precisa dela
        let entrada = ["accounts.google.com", "appleid.apple.com", "www.facebook.com", "m.facebook.com", "login.microsoftonline.com", "login.live.com", "github.com"].contains(url?.host ?? "")
        let livre = !p.bloqueiaJanelas || p.janelasLiberadas.contains(aba.site) || entrada || Self.mesmoSite(url?.host, webView.url?.host)
        if navigationAction.navigationType != .linkActivated && !livre {
            if let url, ["http", "https"].contains(url.scheme ?? "") {
                aba.segurado = Segurado(texto: "Janela bloqueada: \(Endereco.siteCurto(url))", url: url)
            } else {
                aba.aviso = "Janela bloqueada. Para liberar: menu, Ajustes deste site."
            }
            return nil
        }
        return aba.dono?.janela(de: aba, com: configuration)
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard let aba else { return }
        aba.dono?.fecha(aba)
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        let host = origin.host.hasPrefix("www.") ? String(origin.host.dropFirst(4)) : origin.host
        switch Preferencias.shared.atual.captura[host] {
        case true?: decisionHandler(.grant)
        case false?: decisionHandler(.deny)
        case nil: decisionHandler(.prompt)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        guard naTela else { return }
        _ = await Dialogo.mostra(site(frame), message)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        guard naTela else { return false }
        return await Dialogo.mostra(site(frame), message, cancelar: true).ok
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        guard naTela else { return nil }
        let r = await Dialogo.mostra(site(frame), prompt, cancelar: true, campo: defaultText ?? "")
        return r.ok ? r.texto : nil
    }

    /// Aba escondida não pode abrir janela por cima da que você está usando.
    private var naTela: Bool {
        guard let aba, let dono = aba.dono else { return false }
        return dono.atual === aba
    }

    private func site(_ frame: WKFrameInfo) -> String {
        frame.securityOrigin.host.isEmpty ? "Página" : frame.securityOrigin.host
    }
}

/// Janela de pergunta do iPhone, para usar fora das telas em SwiftUI.
@MainActor
enum Dialogo {
    struct Resposta: Sendable {
        var ok = false
        var texto = ""
    }

    static func mostra(_ titulo: String, _ mensagem: String, ok: String = "OK", cancelar: Bool = false, campo: String? = nil) async -> Resposta {
        // Sem lugar para mostrar, responde "não" em vez de deixar o site travado esperando
        guard let topo = topo() else { return Resposta() }
        return await withCheckedContinuation { continua in
            let a = UIAlertController(title: titulo, message: String(mensagem.prefix(1500)), preferredStyle: .alert)
            if let campo { a.addTextField { $0.text = campo } }
            if cancelar {
                a.addAction(UIAlertAction(title: "Cancelar", style: .cancel) { _ in continua.resume(returning: Resposta()) })
            }
            a.addAction(UIAlertAction(title: ok, style: .default) { [weak a] _ in
                continua.resume(returning: Resposta(ok: true, texto: a?.textFields?.first?.text ?? ""))
            })
            topo.present(a, animated: true)
        }
    }

    static func topo() -> UIViewController? {
        let janelas = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        var c = janelas.first(where: \.isKeyWindow)?.rootViewController
        while let acima = c?.presentedViewController { c = acima }
        guard let c, !(c is UIAlertController), !c.isBeingDismissed, c.viewIfLoaded?.window != nil else { return nil }
        return c
    }
}
