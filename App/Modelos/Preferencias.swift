import Foundation
import Nucleo

/// Tudo o que se escolhe nos Ajustes.
struct Escolhas: Codable, Equatable {
    enum Noturno: String, Codable, CaseIterable, Identifiable {
        case desligado, sistema, sempre
        var id: String { rawValue }
        var nome: String { ["desligado": "Desligado", "sistema": "Junto com o iPhone", "sempre": "Sempre"][rawValue]! }
    }

    var buscador = "google"
    var bloqueiaAnuncios = true
    var bloqueiaJanelas = true
    var bloqueiaDesvios = true
    var avisaSemHTTPS = true
    var semCookies = false
    var guardaHistorico = true
    /// Tira a janela de "crie sua conta" que cobre a página
    var semCadastro = false
    var noturno = Noturno.desligado
    /// Barra de endereço embaixo, junto dos botões
    var enderecoEmbaixo = false
    var travaApp = false
    var travaPrivadas = false
    /// Sites onde a pessoa mudou o padrão
    var semBloqueio: Set<String> = []
    var janelasLiberadas: Set<String> = []
    var semNoturno: Set<String> = []
    var zoom: [String: Double] = [:]
    /// O que a pessoa mandou sumir em cada site
    var bloqueados: [String: [String]] = [:]
    /// Câmera e microfone por site: true deixa, false nega
    var captura: [String: Bool] = [:]
}

@MainActor
@Observable
final class Preferencias {
    static let shared = Preferencias()
    var atual: Escolhas { didSet { if atual != oldValue { salva() } } }

    private static let chave = "escolhas"

    private init() { atual = Self.le(UserDefaults.standard.data(forKey: Self.chave)) }

    /// Completa com o padrão o que faltar: uma versão nova do app não apaga as escolhas antigas.
    static func le(_ salvo: Data?) -> Escolhas {
        let padrao = Escolhas()
        guard let salvo, let novo = try? JSONSerialization.jsonObject(with: salvo) as? [String: Any],
              let base = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(padrao)) as? [String: Any],
              let junto = try? JSONSerialization.data(withJSONObject: base.merging(novo) { _, n in n }) else { return padrao }
        return (try? JSONDecoder().decode(Escolhas.self, from: junto)) ?? padrao
    }

    private func salva() { UserDefaults.standard.set(try? JSONEncoder().encode(atual), forKey: Self.chave) }

    var buscador: Buscador { Buscador(rawValue: atual.buscador) ?? .google }
}
