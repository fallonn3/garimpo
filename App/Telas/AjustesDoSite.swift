import Nucleo
import SwiftUI
import WebKit

/// O que muda só no site aberto.
struct AjustesDoSite: View {
    @Environment(\.dismiss) private var sai
    let aba: Aba
    @State private var confirma = false

    var body: some View {
        @Bindable var p = Preferencias.shared
        let site = aba.site
        NavigationStack {
            Form {
                Section {
                    Stepper(value: Binding(get: { p.atual.zoom[site] ?? 1 }, set: { p.atual.zoom[site] = abs($0 - 1) < 0.01 ? nil : $0 }), in: 0.5...3, step: 0.1) {
                        LabeledContent("Zoom", value: (p.atual.zoom[site] ?? 1).formatted(.percent.precision(.fractionLength(0))))
                    }
                    Toggle("Versão de computador", isOn: Binding(get: { aba.computador }, set: { _ in aba.alternaComputador() }))
                    Toggle("Modo noturno neste site", isOn: fora(\.semNoturno, site)).disabled(p.atual.noturno == .desligado)
                }
                Section {
                    Toggle("Bloquear anúncios", isOn: Binding(get: { !p.atual.semBloqueio.contains(site) }, set: { liga in
                        if liga { p.atual.semBloqueio.remove(site) } else { p.atual.semBloqueio.insert(site) }
                        aba.recarrega()
                    })).disabled(!p.atual.bloqueiaAnuncios)
                    Toggle("Deixar abrir janelas", isOn: Binding(get: { p.atual.janelasLiberadas.contains(site) }, set: { if $0 { p.atual.janelasLiberadas.insert(site) } else { p.atual.janelasLiberadas.remove(site) } }))
                    Picker("Câmera e microfone", selection: Binding(get: { p.atual.captura[site] }, set: { p.atual.captura[site] = $0 })) {
                        Text("Perguntar").tag(Bool?.none)
                        Text("Permitir").tag(Bool?.some(true))
                        Text("Negar").tag(Bool?.some(false))
                    }
                } footer: { Text("Se o site ficar quebrado, tente desligar o bloqueio de anúncios aqui.") }
                let sumidos = aba.bloqueadosAqui.count
                if sumidos > 0 {
                    Section {
                        LabeledContent("Itens bloqueados por você", value: "\(sumidos)")
                        Button("Desbloquear o último") { aba.desfazBloqueio() }
                        Button("Desbloquear tudo neste site", role: .destructive) {
                            aba.bloqueadosAgora = []
                            p.atual.bloqueados[site] = nil
                            Task { await aba.mandaRegras() }
                        }
                    }
                }
                Section {
                    Button("Apagar dados deste site", role: .destructive) { confirma = true }
                } footer: { Text("Cookies, arquivos guardados e histórico do site. Você sai da conta nele.") }
            }
            .scrollContentBackground(.hidden)
            .background(Cores.fundo)
            .navigationTitle(site)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Pronto") { sai() } } }
            .confirmationDialog("Apagar os dados de \(site)?", isPresented: $confirma, titleVisibility: .visible) {
                Button("Apagar", role: .destructive) {
                    Task {
                        if let d = aba.dono?.dados(privada: aba.privada) { await DadosDeSites.apaga(site: site, de: d) }
                        Caderno.shared.esquece(site: site)
                        aba.recarrega()
                        sai()
                    }
                }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    private func fora(_ onde: WritableKeyPath<Escolhas, Set<String>>, _ site: String) -> Binding<Bool> {
        let p = Preferencias.shared
        return Binding(get: { !p.atual[keyPath: onde].contains(site) }, set: { if $0 { p.atual[keyPath: onde].remove(site) } else { p.atual[keyPath: onde].insert(site) } })
    }
}

@MainActor
enum DadosDeSites {
    static func lista() async -> [WKWebsiteDataRecord] {
        await WKWebsiteDataStore.default().dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()).sorted { $0.displayName < $1.displayName }
    }

    /// O WebKit agrupa por domínio: "m.site.com" fica em "site.com".
    static func apaga(site: String, de loja: WKWebsiteDataStore) async {
        let tipos = WKWebsiteDataStore.allWebsiteDataTypes()
        let deles = await loja.dataRecords(ofTypes: tipos).filter { site == $0.displayName || site.hasSuffix("." + $0.displayName) }
        await loja.removeData(ofTypes: tipos, for: deles)
    }

    static func apagaTudo() async {
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
}

/// Lista de tudo o que os sites guardaram.
struct TelaDeDados: View {
    @State private var lista: [WKWebsiteDataRecord]?

    var body: some View {
        List {
            ForEach(lista ?? [], id: \.displayName) { Text($0.displayName) }
                .onDelete { q in
                    let saem = q.compactMap { lista?[$0] }
                    lista?.remove(atOffsets: q)
                    Task { await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: saem) }
                }
                .listRowBackground(Cores.cartao)
        }
        .scrollContentBackground(.hidden)
        .background(Cores.fundo)
        .overlay {
            if lista == nil { ProgressView() } else if lista?.isEmpty ?? false { ContentUnavailableView("Nada guardado", systemImage: "tray") }
        }
        .navigationTitle("Dados por site")
        .toolbar { EditButton() }
        .task { lista = await DadosDeSites.lista() }
    }
}
