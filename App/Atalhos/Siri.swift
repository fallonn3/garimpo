import AppIntents
import Foundation

/// Ações para a Siri e o app Atalhos.
struct AbrirSite: AppIntent {
    static let title: LocalizedStringResource = "Abrir site ou buscar"
    static let description = IntentDescription("Abre um endereço ou faz uma busca numa aba nova.")
    static let openAppWhenRun = true
    @Parameter(title: "Endereço ou busca") var texto: String

    @MainActor func perform() async throws -> some IntentResult {
        Abas.shared.mostraGrade = false
        Abas.shared.nova(privada: false)
        Abas.shared.vai(texto)
        return .result()
    }
}

struct BaixarLink: AppIntent {
    static let title: LocalizedStringResource = "Baixar link"
    static let description = IntentDescription("Baixa o arquivo de um link para o Garimpo.")
    static let openAppWhenRun = true
    @Parameter(title: "Link") var link: URL

    @MainActor func perform() async throws -> some IntentResult {
        if ["http", "https"].contains(link.scheme?.lowercased() ?? "") { Abas.shared.atual.baixa(link) }
        return .result()
    }
}

struct NovaPrivada: AppIntent {
    static let title: LocalizedStringResource = "Nova aba privada"
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        Abas.shared.mostraGrade = false
        Abas.shared.nova(privada: true)
        return .result()
    }
}

struct FrasesDaSiri: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AbrirSite(), phrases: ["Buscar no \(.applicationName)", "Abrir site no \(.applicationName)"], shortTitle: "Abrir site", systemImageName: "magnifyingglass")
        AppShortcut(intent: BaixarLink(), phrases: ["Baixar link no \(.applicationName)"], shortTitle: "Baixar link", systemImageName: "arrow.down.circle")
        AppShortcut(intent: NovaPrivada(), phrases: ["Aba privada no \(.applicationName)"], shortTitle: "Aba privada", systemImageName: "eye.slash")
    }
}
