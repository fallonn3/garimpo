import Foundation

struct Visita: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var titulo: String
    var hora = Date()
}

struct Favorito: Codable, Identifiable, Equatable {
    var id = UUID()
    var nome: String
    var url: URL
}

struct Sugestao: Identifiable, Equatable {
    var nome: String
    var url: URL
    var favorito: Bool
    var id: URL { url }
}

/// Histórico e favoritos.
@MainActor
@Observable
final class Caderno {
    static let shared = Caderno()
    private(set) var historico: [Visita] = []
    var favoritos: [Favorito] = [] { didSet { if favoritos != oldValue { grava(favoritos, "favoritos.json") } } }
    @ObservationIgnored private var gravacao: Task<Void, Never>?

    private static let limite = 5000

    private init() {
        historico = Self.le("historico.json") ?? []
        favoritos = Self.le("favoritos.json") ?? [
            ("Google", "https://www.google.com"), ("YouTube", "https://m.youtube.com"), ("Wikipédia", "https://pt.wikipedia.org"),
            ("Archive", "https://archive.org"), ("Pexels", "https://www.pexels.com/pt-br/videos/"), ("Reddit", "https://www.reddit.com"),
            ("G1", "https://g1.globo.com"), ("GitHub", "https://github.com"),
        ].map { Favorito(nome: $0.0, url: URL(string: $0.1)!) }
    }

    func visitou(_ url: URL, titulo: String) {
        guard ["http", "https"].contains(url.scheme ?? "") else { return }
        // Recarregar a mesma página não vira outra linha
        if let i = historico.firstIndex(where: { $0.url == url && $0.hora > Date().addingTimeInterval(-1800) }) { historico.remove(at: i) }
        historico.insert(Visita(url: url, titulo: titulo), at: 0)
        if historico.count > Self.limite { historico.removeLast(historico.count - Self.limite) }
        gravaHistorico()
    }

    func esquece(_ ids: Set<UUID>) { historico.removeAll { ids.contains($0.id) }; gravaHistorico() }
    func esquece(site: String) { historico.removeAll { ($0.url.host ?? "").hasSuffix(site) }; gravaHistorico() }
    func esqueceTudo() { historico = []; gravaHistorico() }
    func traz(_ h: [Visita], _ f: [Favorito]) { historico = h; favoritos = f; gravaHistorico() }

    func ehFavorito(_ url: URL?) -> Bool { favoritos.contains { $0.url == url } }

    func alterna(_ url: URL, nome: String) {
        if ehFavorito(url) { favoritos.removeAll { $0.url == url } } else { favoritos.append(Favorito(nome: nome, url: url)) }
    }

    /// Sugestões para a barra, sem repetir endereço.
    func sugere(_ t: String) -> [Sugestao] {
        func serve(_ n: String, _ u: URL) -> Bool { n.localizedCaseInsensitiveContains(t) || u.absoluteString.localizedCaseInsensitiveContains(t) }
        var vistos = Set<URL>(), saida: [Sugestao] = []
        for f in favoritos where serve(f.nome, f.url) && vistos.insert(f.url).inserted { saida.append(Sugestao(nome: f.nome, url: f.url, favorito: true)) }
        for v in historico where saida.count < 8 && serve(v.titulo, v.url) && vistos.insert(v.url).inserted { saida.append(Sugestao(nome: v.titulo, url: v.url, favorito: false)) }
        return Array(saida.prefix(8))
    }

    private func gravaHistorico() {
        gravacao?.cancel()
        gravacao = Task {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { grava(historico, "historico.json") }
        }
    }

    private static func lugar(_ n: String) -> URL { .applicationSupportDirectory.appending(path: n) }
    private static func le<T: Decodable>(_ n: String) -> T? { (try? Data(contentsOf: lugar(n))).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private func grava<T: Encodable>(_ v: T, _ n: String) {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(v).write(to: Self.lugar(n), options: .atomic)
    }
}
