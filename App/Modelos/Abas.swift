import Nucleo
import SwiftUI
import WebKit

/// Todas as abas abertas e o que está na tela. Sempre existe pelo menos uma.
@MainActor
@Observable
final class Abas {
    static let shared = Abas()
    /// Pedido que veio de fora: widget, Siri ou outro app
    var pedidoDeFora: PedidoDeFora?
    private(set) var lista: [Aba]
    private(set) var atual: Aba
    var mostraGrade = false
    var buscando = false
    /// Muda quando o app tranca: as telas abertas por cima se fecham
    var recolheu = 0

    /// No iOS 26, uma página criada antes da janela do app derruba tudo no primeiro toque.
    @ObservationIgnored private(set) var temJanela = false

    func chegouJanela() {
        guard !temJanela else { return }
        temJanela = true
        atual.acorda()
    }

    /// Cookies e dados das abas privadas: só na memória, e somem quando a última fecha.
    @ObservationIgnored private var dadosPrivados: WKWebsiteDataStore?

    private init() {
        let salvas = Guarda.leAbas()
        let abas = salvas.map { s -> Aba in
            let a = Aba(id: s.id, privada: false, url: s.url, titulo: s.titulo, estado: s.estado)
            a.miniatura = Guarda.leFoto(id: s.id)
            return a
        }
        let primeira = zip(salvas, abas).first { $0.0.atual }?.1 ?? abas.last ?? Aba(privada: false)
        lista = abas.isEmpty ? [primeira] : abas
        atual = primeira
        lista.forEach { $0.dono = self }
        Guarda.limpaFotos(menos: Set(lista.map(\.id)))
        Bloqueador.shared.mudou = { [weak self] in self?.aplicaEscolhas() }
        aplicaCookies()
        #if DEBUG
        // Usado pelo teste no simulador, para abrir direto na página de teste
        if let t = ProcessInfo.processInfo.environment["GARIMPO_ABRE"], let u = URL(string: t) { atual.abre(u) }
        #endif
    }

    func de(privada: Bool) -> [Aba] { lista.filter { $0.privada == privada } }

    var temPrivadaNaTela: Bool {
        atual.privada || (mostraGrade && lista.contains(where: \.privada))
    }

    func dados(privada: Bool) -> WKWebsiteDataStore {
        guard privada else { return .default() }
        if let dadosPrivados { return dadosPrivados }
        let novos = WKWebsiteDataStore.nonPersistent()
        dadosPrivados = novos
        if Preferencias.shared.atual.semCookies { novos.httpCookieStore.setCookiePolicy(.disallow) }
        return novos
    }

    // MARK: Ações

    /// Abre o que foi digitado: endereço ou busca.
    func vai(_ digitado: String) {
        guard let url = Endereco.resolve(digitado, buscador: Preferencias.shared.buscador) else { return }
        atual.abre(url)
        poupaMemoria()
    }

    @discardableResult
    func nova(privada: Bool, url: URL? = nil) -> Aba {
        let a = Aba(privada: privada)
        a.dono = self
        lista.append(a)
        if let url { a.abre(url) }
        seleciona(a)
        return a
    }

    func seleciona(_ aba: Aba) {
        if aba !== atual {
            atual.ultimoUso = Date()
            atual = aba
        }
        aba.acorda()
        poupaMemoria()
        salva()
    }

    /// O site pediu uma janela nova. A configuração tem de ser a que o WebKit mandou.
    func janela(de origem: Aba, com configuracao: WKWebViewConfiguration) -> WKWebView {
        let a = Aba(privada: origem.privada)
        a.dono = self
        a.mae = origem.id
        // Endereço provisório: sem ele a aba mostraria a tela inicial por cima da página
        a.url = URL(string: "about:blank")
        let web = a.cria(com: configuracao)
        let i = lista.firstIndex { $0 === origem } ?? lista.count - 1
        lista.insert(a, at: i + 1)
        seleciona(a)
        return web
    }

    /// Últimas abas normais fechadas, com o histórico delas. Só na memória; privada nunca entra.
    private(set) var fechadas: [(url: URL, titulo: String, estado: Data?)] = []

    private func lembra(_ a: Aba) {
        guard !a.privada, let u = a.url, u.scheme != "about" else { return }
        fechadas.append((u, a.titulo, a.estadoAtual))
        if fechadas.count > 20 { fechadas.removeFirst() }
    }

    func reabre() {
        guard let f = fechadas.popLast() else { return }
        let a = Aba(privada: false, url: f.url, titulo: f.titulo, estado: f.estado)
        a.dono = self
        lista.append(a)
        seleciona(a)
    }

    func fecha(_ aba: Aba) {
        guard let i = lista.firstIndex(where: { $0 === aba }) else { return }
        lembra(aba)
        lista.remove(at: i)
        if aba === atual { atual = proxima(depoisDe: aba, posicao: i) }
        aba.fecha()
        Guarda.apagaFoto(id: aba.id)
        if !lista.contains(where: \.privada) { dadosPrivados = nil }
        atual.acorda()
        salva()
    }

    func fechaTodas(privadas: Bool) {
        let saem = de(privada: privadas)
        lista.removeAll { $0.privada == privadas }
        for a in saem {
            lembra(a)
            a.fecha()
            Guarda.apagaFoto(id: a.id)
        }
        if privadas { dadosPrivados = nil }
        if atual.privada == privadas {
            // Escolhe uma vez só, para não acordar aba por aba
            atual = lista.last ?? novaVazia()
        }
        atual.acorda()
        salva()
    }

    private func proxima(depoisDe aba: Aba, posicao: Int) -> Aba {
        if let mae = lista.first(where: { $0.id == aba.mae }) { return mae }
        // De preferência a vizinha do mesmo tipo; senão, a última normal
        if let v = lista[..<posicao].last(where: { $0.privada == aba.privada }) ?? lista[posicao...].first(where: { $0.privada == aba.privada }) {
            return v
        }
        return lista.last ?? novaVazia()
    }

    private func novaVazia() -> Aba {
        let nova = Aba(privada: false)
        nova.dono = self
        lista.append(nova)
        return nova
    }

    func abreGrade() {
        let a = atual
        // A foto chega um instante depois, sem segurar a animação
        Task { await a.fotografa() }
        withAnimation(.garimpo) { mostraGrade = true }
    }

    /// Passa para a aba vizinha do mesmo tipo.
    func vizinha(_ passo: Int) {
        let l = de(privada: atual.privada)
        guard l.count > 1, let i = l.firstIndex(where: { $0 === atual }) else { return }
        seleciona(l[(i + passo + l.count) % l.count])
    }

    func aplicaEscolhas() {
        lista.forEach { $0.aplicaEscolhas() }
        aplicaCookies()
    }

    private func aplicaCookies() {
        let regra: WKHTTPCookieStore.CookiePolicy = Preferencias.shared.atual.semCookies ? .disallow : .allow
        for d in [WKWebsiteDataStore.default(), dadosPrivados].compactMap({ $0 }) { d.httpCookieStore.setCookiePolicy(regra) }
    }

    /// Links garimpo:// do widget, da Siri e de outros apps.
    func recebe(_ u: URL) {
        guard u.scheme?.lowercased() == "garimpo" else { return }
        let alvo = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "url" }?.value.flatMap { URL(string: $0) }
        let web = alvo.flatMap { ["http", "https"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil }
        mostraGrade = false
        buscando = false
        switch u.host {
        case "busca":
            if atual.url != nil || atual.privada { nova(privada: false) }
            buscando = true
        case "privada": nova(privada: true)
        case "downloads": pedidoDeFora = .downloads
        case "qr": pedidoDeFora = .qr
        case "abrir": if let web { nova(privada: false, url: web) }
        case "baixar": if let web { pedidoDeFora = .baixar(web) }
        default: break
        }
    }

    // MARK: Memória e disco

    /// Deixa vivas a aba atual e mais algumas; as outras dormem para não estourar a memória.
    func poupaMemoria(manter: Int = 5) {
        lista.filter { $0 !== atual && $0.web != nil }
            .sorted { $0.ultimoUso > $1.ultimoUso }
            .dropFirst(manter)
            .forEach { $0.dorme() }
    }

    /// Guarda as abas normais. As privadas nunca vão para o disco.
    func salva() {
        Guarda.salvaAbas(de(privada: false).map {
            AbaSalva(id: $0.id, url: $0.url, titulo: $0.titulo, estado: $0.estadoAtual, atual: $0 === atual)
        })
    }
}

enum PedidoDeFora: Equatable {
    case downloads, qr, baixar(URL)
}
