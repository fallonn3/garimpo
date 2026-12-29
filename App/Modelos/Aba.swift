import Nucleo
import SwiftUI
import WebKit

/// Uma aba. A página (WKWebView) só existe enquanto a aba está acordada; dormindo, ficam a foto e o estado.
@MainActor
@Observable
final class Aba: Identifiable {
    let id: UUID
    let privada: Bool

    private(set) var web: WKWebView?
    var url: URL?
    var titulo = ""
    var progresso = 0.0
    var carregando = false
    var podeVoltar = false
    var podeAvancar = false
    var miniatura: UIImage?
    /// Vídeos e áudios vistos na página atual
    var achados = Achados()
    /// O que estava embaixo do dedo no "tocar e segurar"
    var toque: Toque?
    /// Página que não abriu
    var erro: String?
    /// Recado curto que some sozinho
    var aviso: String?

    @ObservationIgnored weak var dono: Abas?
    @ObservationIgnored var ultimoUso = Date()
    /// Aba que abriu esta: ao fechar, voltamos para ela
    @ObservationIgnored var mae: UUID?
    @ObservationIgnored private var estado: Data?
    @ObservationIgnored private var olheiros: [NSKeyValueObservation] = []
    @ObservationIgnored private lazy var ponte = Ponte(aba: self)

    init(id: UUID = UUID(), privada: Bool, url: URL? = nil, titulo: String = "", estado: Data? = nil) {
        self.id = id
        self.privada = privada
        self.url = url
        self.titulo = titulo
        self.estado = estado
    }

    var nome: String {
        if !titulo.isEmpty { return titulo }
        return url == nil ? "Nova aba" : Endereco.siteCurto(url)
    }

    // MARK: Navegar

    func abre(_ destino: URL) {
        erro = nil
        estado = nil
        url = destino
        cria().load(URLRequest(url: destino))
    }

    func recarrega() {
        guard let web, web.url != nil, erro == nil else {
            if let url { abre(url) }
            return
        }
        web.reload()
    }

    func para() { web?.stopLoading() }
    func volta() { erro = nil; web?.goBack() }
    func avanca() { erro = nil; web?.goForward() }

    /// Volta para a tela inicial do app, sem página nenhuma.
    func vaiParaInicio() {
        solta()
        estado = nil
        url = nil
        titulo = ""
        erro = nil
        miniatura = nil
        achados = Achados()
    }

    // MARK: Acordar e dormir

    func acorda() {
        ultimoUso = Date()
        guard web == nil, let url else { return }
        let nova = cria()
        if let estado {
            nova.interactionState = estado
            self.estado = nil
        }
        // Sem estado guardado (ou estado estragado): abre pelo endereço
        if nova.backForwardList.currentItem == nil { nova.load(URLRequest(url: url)) }
    }

    func dorme() {
        guard web != nil else { return }
        estado = estadoAtual
        solta()
    }

    /// Histórico de voltar/avançar da aba, no formato do próprio WebKit.
    var estadoAtual: Data? { (web?.interactionState as? Data) ?? estado }

    private func solta() {
        olheiros.forEach { $0.invalidate() }
        olheiros = []
        if let web {
            web.stopLoading()
            web.configuration.userContentController.removeAllScriptMessageHandlers()
            web.navigationDelegate = nil
            web.uiDelegate = nil
            web.removeFromSuperview()
        }
        web = nil
        carregando = false
        progresso = 0
        podeVoltar = false
        podeAvancar = false
    }

    func fecha() {
        solta()
        estado = nil
    }

    // MARK: Criar a página

    /// `pronta` vem do WebKit quando um site abre outra janela.
    @discardableResult
    func cria(com pronta: WKWebViewConfiguration? = nil) -> WKWebView {
        if let web { return web }
        let c = pronta ?? Self.configuracao(dados: dono?.dados(privada: privada) ?? .nonPersistent())
        // Controlador novo sempre: o de uma janela aberta pelo site é dividido com a página que abriu
        let controle = WKUserContentController()
        controle.addUserScript(Self.captura)
        controle.add(ponte, name: "garimpo")
        c.userContentController = controle

        let w = WKWebView(frame: .zero, configuration: c)
        w.navigationDelegate = ponte
        w.uiDelegate = ponte
        w.allowsBackForwardNavigationGestures = true
        w.allowsLinkPreview = false // o Garimpo tem o próprio menu ao segurar
        // Só a sobra ao puxar a página; o fundo dela continua branco, que é o que os sites esperam
        w.underPageBackgroundColor = UIColor(Cores.fundo)
        observa(w)
        web = w
        return w
    }

    private static let captura: WKUserScript = {
        let arquivo = Bundle.main.url(forResource: "captura", withExtension: "js")
        let texto = arquivo.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        assert(!texto.isEmpty, "captura.js não veio no pacote")
        return WKUserScript(source: texto, injectionTime: .atDocumentStart, forMainFrameOnly: false)
    }()

    private static func configuracao(dados: WKWebsiteDataStore) -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = dados
        c.allowsInlineMediaPlayback = true
        c.allowsPictureInPictureMediaPlayback = true
        // Vídeo mudo pode começar sozinho; com som, só depois de um toque
        c.mediaTypesRequiringUserActionForPlayback = .audio
        c.upgradeKnownHostsToHTTPS = true
        c.preferences.isElementFullscreenEnabled = true
        c.preferences.isFraudulentWebsiteWarningEnabled = true
        c.preferences.javaScriptCanOpenWindowsAutomatically = false
        // Sem isto alguns sites acham que é um app e entregam uma versão pior
        c.applicationNameForUserAgent = "Version/\(UIDevice.current.systemVersion) Mobile/15E148 Safari/604.1"
        return c
    }

    private func observa(_ w: WKWebView) {
        olheiros = [
            w.observe(\.title, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { if let t = w.title, !t.isEmpty { self?.titulo = t } }
            },
            w.observe(\.url, options: [.new]) { [weak self] w, _ in
                // Fica nulo por um instante quando uma página falha: mantém o último
                MainActor.assumeIsolated { if let u = w.url { self?.url = u } }
            },
            w.observe(\.estimatedProgress, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { self?.progresso = w.estimatedProgress }
            },
            w.observe(\.isLoading, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { self?.carregando = w.isLoading }
            },
            w.observe(\.canGoBack, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { self?.podeVoltar = w.canGoBack }
            },
            w.observe(\.canGoForward, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { self?.podeAvancar = w.canGoForward }
            },
        ]
    }

    // MARK: Foto para a grade

    func fotografa() async {
        guard let web, web.window != nil, web.bounds.width > 0, erro == nil else { return }
        let c = WKSnapshotConfiguration()
        c.snapshotWidth = 400
        guard let foto = try? await web.takeSnapshot(configuration: c) else { return }
        miniatura = foto
        // Aba privada nunca vai para o disco
        if !privada { Guarda.salvaFoto(foto, id: id) }
    }

    // MARK: Relatório do teste

    /// Resumo do que foi achado, sem os links completos (eles podem ter senha de acesso dentro).
    var relatorio: String {
        var linhas = ["Garimpo · \(Endereco.siteCurto(url))"]
        for m in achados.midias {
            var partes = [m.tipo.nome, m.url.host ?? "", m.url.pathExtension.isEmpty ? "sem final" : "." + m.url.pathExtension]
            if !m.detalhes.isEmpty { partes.append(m.detalhes) }
            if m.cifrada { partes.append("AES-128") }
            if m.protegida { partes.append("DRM") }
            linhas.append("- " + partes.joined(separator: " | "))
        }
        if achados.midias.isEmpty { linhas.append("- nenhum link achado") }
        if achados.montadoPelaPagina { linhas.append("- vídeo montado pela página (blob)") }
        if achados.temProtecao { linhas.append("- a página usa DRM") }
        return linhas.joined(separator: "\n")
    }
}
