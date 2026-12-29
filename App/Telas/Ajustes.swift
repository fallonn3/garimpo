import Nucleo
import SwiftUI

struct Ajustes: View {
    @Environment(\.dismiss) private var sai
    @AppStorage(Chaves.buscador) private var buscador = Buscador.google

    private var versao: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "?") (\(i?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Busca") {
                    Picker("Buscador", selection: $buscador) {
                        ForEach(Buscador.allCases) { Text($0.nome).tag($0) }
                    }
                }
                .listRowBackground(Cores.cartao)
                Section("Sobre") {
                    LabeledContent("Versão", value: versao)
                }
                .listRowBackground(Cores.cartao)
            }
            .scrollContentBackground(.hidden)
            .background(Cores.fundo)
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Pronto") { sai() } } }
        }
    }
}
