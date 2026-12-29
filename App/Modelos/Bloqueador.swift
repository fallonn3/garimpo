import Nucleo
import WebKit

/// Bloqueio de anúncios e rastreadores. Vem com uma lista básica e baixa as completas sozinho.
@MainActor
@Observable
final class Bloqueador {
    static let shared = Bloqueador()
    private(set) var atualizando = false
    private(set) var quantas = UserDefaults.standard.integer(forKey: "filtros.quantas")
    private(set) var quando = UserDefaults.standard.object(forKey: "filtros.quando") as? Date
    @ObservationIgnored private(set) var listas: [WKContentRuleList] = []
    @ObservationIgnored var mudou: (() -> Void)?

    private static let versao = 2
    private static let fontes = [
        "https://easylist.to/easylist/easylist.txt",
        "https://easylist.to/easylist/easyprivacy.txt",
    ]
    /// Para funcionar já na primeira abertura, antes de baixar as listas
    private static let basica = ["doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google.com", "google-analytics.com", "googletagservices.com",
        "amazon-adsystem.com", "adnxs.com", "taboola.com", "outbrain.com", "criteo.com", "criteo.net", "pubmatic.com", "rubiconproject.com", "openx.net", "casalemedia.com",
        "scorecardresearch.com", "popads.net", "popcash.net", "propellerads.com", "onclickads.net", "exoclick.com", "juicyads.com", "adsterra.com", "mgid.com", "revcontent.com",
        "hotjar.com", "smartadserver.com", "teads.tv", "adform.net", "bidswitch.net", "moatads.com", "quantserve.com", "zedo.com", "adcolony.com", "clickadu.com"]

    private init() { Task { await carrega() } }

    private func carrega() async {
        let loja = WKContentRuleListStore.default()!
        for n in UserDefaults.standard.stringArray(forKey: "filtros.nomes") ?? [] {
            if let l = try? await loja.contentRuleList(forIdentifier: n) { listas.append(l) }
        }
        if listas.isEmpty {
            let (b, _) = Filtros.converte(Self.basica.map { "||\($0)^$third-party" }.joined(separator: "\n"))
            listas = await Self.compila(b + Filtros.videoLivre, nome: "basica")
        }
        mudou?()
        // As regras mudaram de formato: refaz mesmo sem ter passado uma semana
        let velhas = UserDefaults.standard.integer(forKey: "filtros.versao") < Self.versao
        if velhas || quando.map({ $0 < Date().addingTimeInterval(-7 * 86400) }) ?? true { await atualiza() }
    }

    func atualiza() async {
        guard !atualizando else { return }
        atualizando = true
        defer { atualizando = false }
        var novas: [WKContentRuleList] = [], total = 0
        var textos: [String] = []
        for f in Self.fontes {
            guard let (dados, r) = try? await URLSession.shared.data(from: URL(string: f)!), (r as? HTTPURLResponse)?.statusCode == 200 else { return }
            textos.append(String(decoding: dados, as: UTF8.self))
        }
        // A liberação de uma lista vale também para a outra
        let partes = await Task.detached { [textos] () -> [[[RegraDeBloqueio]]] in
            let lidas = textos.map { Filtros.converte($0) }
            let libera = lidas.flatMap(\.libera) + Filtros.videoLivre
            return lidas.map { Filtros.blocos($0.bloqueia, libera: libera) }
        }.value
        for (n, blocos) in partes.enumerated() {
            guard !blocos.isEmpty else { return }
            for (m, b) in blocos.enumerated() {
                let feitas = await Self.compila(b, nome: "lista\(n)-\(m)-\(Int(Date().timeIntervalSince1970))")
                novas += feitas
                if !feitas.isEmpty { total += b.count }
            }
        }
        guard !novas.isEmpty else { return }
        let antigas = UserDefaults.standard.stringArray(forKey: "filtros.nomes") ?? []
        listas = novas
        quantas = total
        quando = Date()
        UserDefaults.standard.set(novas.compactMap { $0.identifier }, forKey: "filtros.nomes")
        UserDefaults.standard.set(Self.versao, forKey: "filtros.versao")
        UserDefaults.standard.set(total, forKey: "filtros.quantas")
        UserDefaults.standard.set(quando, forKey: "filtros.quando")
        mudou?()
        for a in antigas { try? await WKContentRuleListStore.default().removeContentRuleList(forIdentifier: a) }
    }

    /// Uma regra ruim derruba o bloco inteiro: nesse caso divide ao meio até isolar a culpada.
    private static func compila(_ regras: [RegraDeBloqueio], nome: String) async -> [WKContentRuleList] {
        guard !regras.isEmpty else { return [] }
        let json = await Task.detached { (try? JSONEncoder().encode(regras)).map { String(decoding: $0, as: UTF8.self) } ?? "[]" }.value
        if let l = try? await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: nome, encodedContentRuleList: json) { return [l] }
        guard regras.count > 200 else { return [] }
        let meio = regras.count / 2
        return await compila(Array(regras[..<meio]), nome: nome + "a") + compila(Array(regras[meio...]), nome: nome + "b")
    }

    func aplica(_ c: WKUserContentController, site: String) {
        c.removeAllContentRuleLists()
        let p = Preferencias.shared.atual
        guard p.bloqueiaAnuncios, !p.semBloqueio.contains(site) else { return }
        listas.forEach { c.add($0) }
    }
}
