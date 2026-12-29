import Nucleo
import SwiftUI
import WebKit

struct Segurado: Equatable {
    var texto: String
    var url: URL
}

struct Leitura: Identifiable, Equatable {
    let id = UUID()
    var titulo: String
    var html: String
    var site: String
}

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
    /// Vídeo esperando a escolha da qualidade
    var escolheQualidade: Midia?
    /// A pessoa dispensou o aviso de vídeo desta página
    var faixaFechada = false
    @ObservationIgnored let dedo = Dedo()
    /// Cor que o site pede para as barras em volta dele
    var corDoSite: UIColor?
    /// Mira ligada: cada toque captura em vez de clicar
    var mira = false
    /// Escolhendo na página o que vai sumir
    var bloqueando = false
    /// Gravando a imagem do vídeo que está tocando na página
    var gravacao: GravacaoDaPagina?
    var alvo: Alvo?
    var bloqueadosAgora: [String] = []
    /// Barra encolhida enquanto a pessoa desce a página
    var recolhida = false
    @ObservationIgnored private var alturaAnterior = 0.0
    /// Fotos da página, lidas quando a galeria abre
    var fotos: [Foto] = []
    /// Página que não abriu
    var erro: String?
    /// Janela ou desvio que o Garimpo segurou
    var segurado: Segurado?
    /// Site sem HTTPS esperando a pessoa decidir
    var semHTTPS: URL?
    var leitura: Leitura?
    var temLeitura = false
    var traduzida = false
    /// Pediu para traduzir e o tradutor ainda não pegou
    var querTraduzir = false
    /// Versão de computador do site
    private(set) var computador = false
    /// Recado curto que some sozinho
    var aviso: String?

    @ObservationIgnored weak var dono: Abas?
    @ObservationIgnored var ultimoUso = Date()
    /// Aba que abriu esta: ao fechar, voltamos para ela
    @ObservationIgnored var mae: UUID?
    @ObservationIgnored private var estado: Data?
    @ObservationIgnored private var olheiros: [NSKeyValueObservation] = []
    /// Endereços sem HTTPS que a pessoa aceitou nesta aba
    @ObservationIgnored var aceitos: Set<String> = []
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

    /// `origem`: página de onde o link saiu; alguns servidores de vídeo exigem.
    func abre(_ destino: URL, origem: URL? = nil) {
        erro = nil
        semHTTPS = nil
        estado = nil
        url = destino
        guard dono?.temJanela ?? false else { return } // abre sozinha quando a janela chegar
        var r = URLRequest(url: destino)
        if let origem { r.setValue(origem.absoluteString, forHTTPHeaderField: "Referer") }
        cria().load(r)
    }

    /// Página com player para um link de transmissão. Entra no histórico: "Voltar" funciona, e recarregar pede o link de novo.
    func mostraTransmissao(_ u: URL) {
        let html = """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="theme-color" content="#000000"><title>Transmissão</title>
        <style>html,body{margin:0;height:100%;background:#000;color:#ddd;font:16px -apple-system;text-align:center}
        body{display:flex;flex-direction:column;justify-content:center}video{width:100%;max-height:100%}p{padding:0 24px;line-height:1.5}</style>
        <video controls autoplay playsinline></video><p hidden>Este link não tocou aqui. Ele pode ter vencido, ou o site só deixa tocar dentro da página dele.</p>
        <script>
        const v = document.querySelector('video'), p = document.querySelector('p');
        v.onerror = () => { v.hidden = true; p.hidden = false; };
        v.src = location.href;
        // Com som, o iPhone pode exigir um toque: começa mudo
        v.play().catch(() => { if (!v.error) { v.muted = true; v.play().catch(() => {}); } });
        </script>
        """
        // Depois que o WebKit terminar de cancelar o que estava abrindo
        Task { [weak self] in self?.web?.loadSimulatedRequest(URLRequest(url: u), responseHTML: html) }
    }

    func recarrega() {
        guard let web, web.url != nil, erro == nil else {
            if let url { abre(url) }
            return
        }
        web.reload()
    }

    func para() { web?.stopLoading() }
    /// Desiste do site sem HTTPS e fica onde estava.
    func desisteSemHTTPS() {
        semHTTPS = nil
        if let u = web?.url { url = u } else { vaiParaInicio() }
    }
    func volta() { erro = nil; semHTTPS = nil; web?.goBack() }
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
        guard web == nil, let url, dono?.temJanela ?? false else { return }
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
        guardaGravacao()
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
        toque = nil
        escolheQualidade = nil
        faixaFechada = false
        corDoSite = nil
        recolhida = false
        mira = false
        fotos = []
        leitura = nil
        segurado = nil
        semHTTPS = nil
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
        controle.add(ponte, name: "garimpo")
        controle.add(ponte, contentWorld: .defaultClient, name: "garimpo")
        Self.poeScripts(controle)
        Bloqueador.shared.aplica(controle, site: Endereco.siteCurto(url))
        c.userContentController = controle

        let w = WKWebView(frame: .zero, configuration: c)
        w.navigationDelegate = ponte
        w.uiDelegate = ponte
        w.allowsBackForwardNavigationGestures = true
        w.allowsLinkPreview = false // o Garimpo tem o próprio menu ao segurar
        // Só a sobra ao puxar a página; o fundo dela continua branco, que é o que os sites esperam
        w.underPageBackgroundColor = UIColor(Cores.fundo)
        w.isFindInteractionEnabled = true
        w.customUserAgent = computador ? Self.agenteDeComputador : nil
        dedo.cancelsTouchesInView = false
        w.addGestureRecognizer(dedo)
        observa(w)
        web = w
        return w
    }

    private static func script(_ nome: String) -> String {
        let texto = Bundle.main.url(forResource: nome, withExtension: "js").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        assert(!texto.isEmpty, "\(nome).js não veio no pacote")
        return texto
    }

    private static let captura = script("captura")
    private static let pagina = script("pagina")
    static let agenteDeComputador = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(UIDevice.current.systemVersion) Safari/605.1.15"

    private static func poeScripts(_ c: WKUserContentController) {
        c.removeAllUserScripts()
        c.addUserScript(WKUserScript(source: captura, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let fora = (try? JSONEncoder().encode(Preferencias.shared.atual.semNoturno)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
        let noite = "garimpo.noite(\(noturno) && !\(fora).includes(location.hostname.replace(/^www\\./, '')));"
        let livre = "garimpo.livre(\(Preferencias.shared.atual.semCadastro));"
        let sumir = (try? JSONEncoder().encode(Preferencias.shared.atual.bloqueados)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        let regras = "garimpo.regras((\(sumir))[location.hostname.replace(/^www\\./, '')] || []);"
        c.addUserScript(WKUserScript(source: pagina + "\n" + noite + livre + regras, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
    }

    private static var noturno: Bool {
        switch Preferencias.shared.atual.noturno {
        case .desligado: return false
        case .sempre: return true
        case .sistema: return UIScreen.main.traitCollection.userInterfaceStyle == .dark
        }
    }

    // MARK: Escolhas dos Ajustes na página

    var site: String { Endereco.siteCurto(url) }

    func aplicaEscolhas() {
        guard let web else { return }
        let c = web.configuration.userContentController
        Self.poeScripts(c)
        Bloqueador.shared.aplica(c, site: site)
        aplicaNaPagina()
    }

    func aplicaNaPagina() {
        let p = Preferencias.shared.atual
        web?.pageZoom = p.zoom[site] ?? 1
        Task { _ = try? await chama("garimpo.noite(liga)", ["liga": Self.noturno && !p.semNoturno.contains(site)]) }
        Task { _ = try? await chama("garimpo.livre(liga)", ["liga": p.semCadastro]) }
        Task { await mandaRegras() }
    }

    /// Roda uma função nossa na página, num mundo que o site não enxerga.
    @discardableResult
    func chama(_ js: String, _ dados: [String: Any] = [:]) async throws -> Any? {
        guard let web else { return nil }
        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<Any?, Error>) in
            web.garimpoRoda(js, dados: dados) { valor, erro in
                if let erro { c.resume(throwing: erro) } else { c.resume(returning: valor) }
            }
        }
    }

    func alternaComputador() {
        computador.toggle()
        web?.customUserAgent = computador ? Self.agenteDeComputador : nil
        web?.reloadFromOrigin()
    }

    // MARK: Ferramentas da página

    func procura() { web?.findInteraction?.presentFindNavigator(showingReplace: false) }

    func imprime() {
        guard let web else { return }
        let c = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = nome
        c.printInfo = info
        c.printFormatter = web.viewPrintFormatter()
        c.present(animated: true)
    }

    func salvaPDF() async {
        guard let web else { return }
        let feito: Data? = await withCheckedContinuation { c in web.garimpoPDF { d, _ in c.resume(returning: d) } }
        guard let dados = feito else { aviso = "Não deu para fazer o PDF."; return }
        let arquivo = FileManager.default.temporaryDirectory.appendingPathComponent(NomeDeArquivo.monta(titulo: nome, sugerido: "pagina.pdf", url: url ?? URL(string: "https://x/")!, mime: nil))
        try? dados.write(to: arquivo)
        aviso = Baixador.shared.importa(arquivo, move: true, pagina: url) ? "PDF salvo nos downloads" : "Não deu para salvar o PDF."
    }

    func abreLeitura() async {
        guard let r = (try? await chama("return garimpo.leitura()")) as? [String: Any], let html = r["html"] as? String, !html.isEmpty else {
            aviso = "Esta página não tem um texto para o modo leitura."
            return
        }
        leitura = Leitura(titulo: r["titulo"] as? String ?? nome, html: html, site: site)
    }

    func traduz() {
        if traduzida {
            traduzida = false
            Task { _ = try? await chama("garimpo.original()") }
        } else if #available(iOS 18, *) {
            aviso = "Traduzindo…"
            querTraduzir = true
        } else if let url, var c = URLComponents(string: "https://translate.google.com/translate") {
            // Antes do iOS 18 a tradução no aparelho não existe para apps
            c.queryItems = [.init(name: "sl", value: "auto"), .init(name: "tl", value: "pt"), .init(name: "u", value: url.absoluteString)]
            if let t = c.url { abre(t) }
        }
    }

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

    /// Descer encolhe a barra; subir um pouco ou chegar ao topo traz de volta.
    private func rolou(_ s: UIScrollView) {
        let y = s.contentOffset.y, fim = s.contentSize.height - s.bounds.height
        // Só quando é o dedo da pessoa, e fora do elástico das pontas
        guard s.isTracking || s.isDecelerating, fim > 400, !mira else { return }
        if y < 40 { if recolhida { withAnimation(.garimpo) { recolhida = false } }; alturaAnterior = y; return }
        guard y < fim - 10 else { return }
        if y - alturaAnterior > 60 {
            alturaAnterior = y
            if !recolhida { withAnimation(.garimpo) { recolhida = true } }
        } else if alturaAnterior - y > 40 {
            alturaAnterior = y
            if recolhida { withAnimation(.garimpo) { recolhida = false } }
        } else if (y > alturaAnterior) != recolhida { return } else { alturaAnterior = y }
    }

    private func observa(_ w: WKWebView) {
        olheiros = [
            w.scrollView.observe(\.contentOffset) { [weak self] s, _ in
                MainActor.assumeIsolated { self?.rolou(s) }
            },
            w.observe(\.themeColor) { [weak self] w, _ in
                MainActor.assumeIsolated { self?.corDoSite = w.themeColor }
            },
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
            if m.buscada { partes.append("pedaço?") }
            if m.espera { partes.append("clipe de espera") }
            if m.suposta { partes.append("só escrito na página") }
            if !m.filhas.isEmpty { partes.append("\(m.filhas.count) qualidades") }
            linhas.append("- " + partes.joined(separator: " | "))
        }
        if achados.midias.isEmpty { linhas.append("- nenhum link achado") }
        if achados.montadoPelaPagina { linhas.append("- vídeo montado pela página (blob)") }
        if achados.direta { linhas.append("- transmissão direta (WebRTC ou WebSocket)") }
        linhas.append("- iOS \(UIDevice.current.systemVersion), bloqueio \(Preferencias.shared.atual.bloqueiaAnuncios && !Preferencias.shared.atual.semBloqueio.contains(site) ? "ligado" : "desligado")")
        if achados.temProtecao { linhas.append("- a página usa DRM") }
        return linhas.joined(separator: "\n")
    }
}
