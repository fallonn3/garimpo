import Nucleo
import SwiftUI
import WebKit

/// Todas as abas abertas e o que está na tela. Sempre existe pelo menos uma.
@MainActor
@Observable
final class Abas {
    private(set) var lista: [Aba]
    private(set) var atual: Aba
    var mostraGrade = false
    var buscando = false

    /// Cookies e dados das abas privadas: só na memória, e somem quando a última fecha.
    @ObservationIgnored private var dadosPrivados: WKWebsiteDataStore?

    init() {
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
        atual.acorda()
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
        return novos
    }

    // MARK: Ações

    /// Abre o que foi digitado: endereço ou busca.
    func vai(_ digitado: String) {
        let salvo = UserDefaults.standard.string(forKey: Chaves.buscador) ?? ""
        guard let url = Endereco.resolve(digitado, buscador: Buscador(rawValue: salvo) ?? .google) else { return }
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

    func fecha(_ aba: Aba) {
        guard let i = lista.firstIndex(where: { $0 === aba }) else { return }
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

enum Chaves {
    static let buscador = "buscador"
}
