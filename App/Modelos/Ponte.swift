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

    init(aba: Aba) {
        self.aba = aba
        super.init()
    }

    // MARK: Script de captura

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let aba, message.webView === aba.web, let corpo = message.body as? [String: Any] else { return }
        switch corpo["evento"] as? String {
        case "midia":
            guard let m = Midia(mensagem: corpo) else { return }
            var novos = aba.achados
            novos.junta(m)
            if novos != aba.achados { aba.achados = novos }
        case "toque":
            guard naTela, aba.toque == nil, let t = Toque(mensagem: corpo) else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            aba.toque = t
        case "blob":
            aba.achados.montadoPelaPagina = true
        case "drm":
            aba.achados.temProtecao = true
        default:
            break
        }
    }

    // MARK: Navegação

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        jaPediuApp = false
        aba?.erro = nil
        aba?.achados = Achados()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let aba else { return }
        aba.dono?.salva()
        Task {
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
        if let u = e.userInfo[NSURLErrorFailingURLErrorKey] as? URL { aba.url = u }
        aba.erro = e.localizedDescription
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // O iOS matou a página por falta de memória
        webView.reload()
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        switch url.scheme?.lowercased() {
        case "http", "https":
            if navigationAction.targetFrame?.isMainFrame ?? true { pedidoComum = (navigationAction.request.httpMethod ?? "GET") == "GET" }
            guard navigationAction.shouldPerformDownload else { return .allow }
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
        return aba.dono?.janela(de: aba, com: configuration)
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard let aba else { return }
        aba.dono?.fecha(aba)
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
