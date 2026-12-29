import SwiftUI
import WebKit

/// Só o texto e as fotos da página, com letra e fundo à escolha.
struct TelaDeLeitura: View {
    @Environment(\.dismiss) private var sai
    let leitura: Leitura
    let aba: Aba
    @AppStorage("leitura.letra") private var letra = 19
    @AppStorage("leitura.serifa") private var serifa = true
    @Environment(\.colorScheme) private var tema

    var body: some View {
        NavigationStack {
            Folha(html: html) { u in aba.abre(u); sai() }
                .ignoresSafeArea(edges: .bottom)
                .background(Cores.fundo)
                .navigationTitle(leitura.site)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("Letra menor", systemImage: "textformat.size.smaller") { letra = max(14, letra - 1) }
                        Button("Letra maior", systemImage: "textformat.size.larger") { letra = min(32, letra + 1) }
                        Button("Trocar a letra", systemImage: "textformat") { serifa.toggle() }
                    }
                    ToolbarItem(placement: .topBarTrailing) { Button("Pronto") { sai() } }
                }
        }
    }

    private var html: String {
        let titulo = leitura.titulo.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        let (fundo, texto, ouro) = tema == .dark ? ("#0B1214", "#E4E1D8", "#F2C14E") : ("#F4F2EC", "#152023", "#8A5E00")
        return """
        <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src http: https:; style-src 'unsafe-inline'">
        <style>body{margin:0 auto;max-width:42rem;padding:20px 20px 60px;background:\(fundo);color:\(texto);
        font:\(letra)px/1.6 \(serifa ? "ui-serif,Georgia,serif" : "-apple-system,sans-serif");overflow-wrap:break-word;-webkit-text-size-adjust:none}
        h1{font-size:1.5em;line-height:1.25}a{color:\(ouro)}img{max-width:100%;height:auto;border-radius:12px}pre{overflow-x:auto}
        blockquote{margin:0;padding-left:16px;border-left:3px solid \(ouro)}figcaption{font-size:.8em;opacity:.7}figure{margin:1em 0}table{display:block;overflow-x:auto}</style>
        <h1>\(titulo)</h1>\(leitura.html)
        """
    }

    private struct Folha: UIViewRepresentable {
        let html: String
        let abre: (URL) -> Void

        final class Guia: NSObject, WKNavigationDelegate {
            var abre: ((URL) -> Void)?
            var mostrado = ""

            func webView(_ webView: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
                guard a.navigationType == .linkActivated else { return .allow }
                if let u = a.request.url { abre?(u) }
                return .cancel
            }
        }

        func makeCoordinator() -> Guia { Guia() }

        func makeUIView(context: Context) -> WKWebView {
            let c = WKWebViewConfiguration()
            c.defaultWebpagePreferences.allowsContentJavaScript = false
            c.websiteDataStore = .nonPersistent()
            let w = WKWebView(frame: .zero, configuration: c)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.navigationDelegate = context.coordinator
            return w
        }

        func updateUIView(_ w: WKWebView, context: Context) {
            context.coordinator.abre = abre
            guard context.coordinator.mostrado != html else { return }
            context.coordinator.mostrado = html
            w.loadHTMLString(html, baseURL: nil)
        }
    }
}
