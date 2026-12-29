import Nucleo
import SwiftUI
import UniformTypeIdentifiers

struct Ajustes: View {
    @Environment(\.dismiss) private var sai
    @State private var confirma = false
    @State private var importa = false
    @State private var recado: String?
    @State private var copia: URL?

    private var versao: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        @Bindable var p = Preferencias.shared
        let b = Bloqueador.shared
        NavigationStack {
            Form {
                Group {
                    Section("Navegação") {
                        Picker("Barra de endereço", selection: $p.atual.enderecoEmbaixo) { Text("Em cima").tag(false); Text("Embaixo").tag(true) }
                        Picker("Buscador", selection: $p.atual.buscador) { ForEach(Buscador.allCases) { Text($0.nome).tag($0.rawValue) } }
                        Picker("Modo noturno nos sites", selection: $p.atual.noturno) { ForEach(Escolhas.Noturno.allCases) { Text($0.nome).tag($0) } }
                    }
                    Section {
                        Toggle("Anúncios e rastreadores", isOn: $p.atual.bloqueiaAnuncios)
                        Toggle("Janelas que abrem sozinhas", isOn: $p.atual.bloqueiaJanelas)
                        Toggle("Desvios para outros sites", isOn: $p.atual.bloqueiaDesvios)
                        Toggle("Avisos de \u{201C}crie sua conta\u{201D}", isOn: $p.atual.semCadastro)
                        Button { Task { await b.atualiza() } } label: {
                            LabeledContent("Atualizar listas") { if b.atualizando { ProgressView() } }
                        }
                        .disabled(b.atualizando)
                    } header: { Text("Bloquear") } footer: {
                        Text(b.quando.map { "\(b.quantas.formatted()) regras, de \($0.formatted(date: .abbreviated, time: .shortened)). Atualiza sozinho toda semana." } ?? "Usando a lista básica. As completas (EasyList e EasyPrivacy) baixam sozinhas.")
                    }
                    Section {
                        Toggle("Avisar em site sem HTTPS", isOn: $p.atual.avisaSemHTTPS)
                        Toggle("Bloquear todos os cookies", isOn: $p.atual.semCookies)
                        Toggle("Guardar histórico", isOn: $p.atual.guardaHistorico)
                        NavigationLink("Dados por site") { TelaDeDados() }
                        Button("Limpar dados de navegação", role: .destructive) { confirma = true }
                    } header: { Text("Privacidade") } footer: { Text("Sem cookies, quase todo site com login para de funcionar. O aviso de site perigoso do iPhone fica sempre ligado.") }
                    Section {
                        Toggle("Trancar o app", isOn: trava(\.travaApp))
                        Toggle("Trancar as abas privadas", isOn: trava(\.travaPrivadas))
                    } header: { Text("Face ID ou senha do iPhone") } footer: { Text("O cofre, dentro dos downloads, fica sempre trancado.") }
                    Section {
                        if let copia { ShareLink("Enviar a cópia", item: copia) } else { Button("Criar cópia dos ajustes") { copia = Copia.cria() } }
                        Button("Trazer de uma cópia") { importa = true }
                    } header: { Text("Cópia de segurança") } footer: { Text("Leva ajustes, favoritos e histórico. Downloads e cofre ficam de fora.") }
                    Section("Sobre") {
                        NavigationLink("VPN") { SobreVPN() }
                        LabeledContent("Versão", value: versao)
                    }
                }
                .listRowBackground(Cores.cartao)
            }
            .scrollContentBackground(.hidden)
            .background(Cores.fundo)
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Pronto") { sai() } } }
            .confirmationDialog("Apagar histórico, cookies e arquivos dos sites? Você sai das contas.", isPresented: $confirma, titleVisibility: .visible) {
                Button("Apagar", role: .destructive) {
                    Caderno.shared.esqueceTudo()
                    Task { await DadosDeSites.apagaTudo(); recado = "Dados apagados" }
                }
                Button("Cancelar", role: .cancel) {}
            }
            .fileImporter(isPresented: $importa, allowedContentTypes: [.json]) { r in
                if let u = try? r.get() { recado = Copia.traz(u) ? "Cópia trazida" : "Este arquivo não é uma cópia do Garimpo." }
            }
            .alert(recado ?? "", isPresented: Binding(get: { recado != nil }, set: { if !$0 { recado = nil } })) { Button("OK") {} }
        }
    }

    /// Ligar ou desligar uma trava também pede Face ID.
    private func trava(_ qual: WritableKeyPath<Escolhas, Bool>) -> Binding<Bool> {
        let p = Preferencias.shared
        return Binding(get: { p.atual[keyPath: qual] }, set: { liga in
            guard Tranca.disponivel else { recado = "Crie uma senha no iPhone primeiro (Ajustes, Face ID e Código)."; return }
            Task {
                guard await Tranca.shared.pergunta(liga ? "Ligar a trava" : "Desligar a trava") else { return }
                Tranca.shared.jaAbriu()
                p.atual[keyPath: qual] = liga
            }
        })
    }
}

/// Cópia de ajustes, favoritos e histórico num arquivo (faz o papel do iCloud).
@MainActor
enum Copia {
    private struct Tudo: Codable {
        var garimpo = 1
        var escolhas: Escolhas
        var favoritos: [Favorito]
        var historico: [Visita]
    }

    static func cria() -> URL? {
        let t = Tudo(escolhas: Preferencias.shared.atual, favoritos: Caderno.shared.favoritos, historico: Caderno.shared.historico)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("Garimpo \(Date().formatted(.iso8601.year().month().day())).json")
        return (try? JSONEncoder().encode(t).write(to: u, options: .atomic)).map { u }
    }

    static func traz(_ u: URL) -> Bool {
        let entrou = u.startAccessingSecurityScopedResource()
        defer { if entrou { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: u), var t = try? JSONDecoder().decode(Tudo.self, from: d) else { return false }
        // As travas deste iPhone não mudam por causa de um arquivo
        t.escolhas.travaApp = Preferencias.shared.atual.travaApp
        t.escolhas.travaPrivadas = Preferencias.shared.atual.travaPrivadas
        Preferencias.shared.atual = t.escolhas
        Caderno.shared.traz(t.historico, t.favoritos)
        return true
    }
}

private struct SobreVPN: View {
    var body: some View {
        ScrollView {
            Text("""
            O Garimpo não tem VPN própria. Uma VPN precisa de um servidor ligado o tempo todo, que custa por mês, e de uma permissão especial da Apple.

            Se você usar um app de VPN no iPhone (WireGuard, por exemplo), ele já protege tudo o que passa pelo Garimpo, sem configurar nada aqui.
            """)
            .foregroundStyle(Cores.texto)
            .padding(20)
        }
        .background(Cores.fundo)
        .navigationTitle("VPN")
    }
}
