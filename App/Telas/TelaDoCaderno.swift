import Nucleo
import SwiftUI

/// Favoritos e histórico.
struct TelaDoCaderno: View {
    @Environment(Abas.self) private var abas
    @Environment(\.dismiss) private var sai
    let aba: Aba
    @State private var historico = false
    @State private var busca = ""
    @State private var limpa = false

    private var c: Caderno { .shared }

    private struct Dia: Identifiable {
        var id: Date
        var visitas: [Visita]
    }

    private var dias: [Dia] {
        let l = c.historico.filter { busca.isEmpty || $0.titulo.localizedCaseInsensitiveContains(busca) || $0.url.absoluteString.localizedCaseInsensitiveContains(busca) }
        return Dictionary(grouping: l) { Calendar.current.startOfDay(for: $0.hora) }.sorted { $0.key > $1.key }.map { Dia(id: $0.key, visitas: $0.value) }
    }

    var body: some View {
        NavigationStack {
            List {
                if historico {
                    ForEach(dias) { d in
                        Section(d.id.formatted(date: .complete, time: .omitted)) {
                            ForEach(d.visitas) { v in linha(v.titulo, v.url, v.hora.formatted(date: .omitted, time: .shortened)) }
                                .onDelete { q in c.esquece(Set(q.map { d.visitas[$0].id })) }
                        }
                        .listRowBackground(Cores.cartao)
                    }
                } else {
                    let l = c.favoritos.filter { busca.isEmpty || $0.nome.localizedCaseInsensitiveContains(busca) || $0.url.absoluteString.localizedCaseInsensitiveContains(busca) }
                    ForEach(l) { f in linha(f.nome, f.url, "") }
                        .onDelete { q in let ids = q.map { l[$0].id }; c.favoritos.removeAll { ids.contains($0.id) } }
                        .onMove { de, para in if busca.isEmpty { c.favoritos.move(fromOffsets: de, toOffset: para) } }
                        .listRowBackground(Cores.cartao)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Cores.fundo)
            .overlay {
                if historico ? dias.isEmpty : c.favoritos.isEmpty {
                    ContentUnavailableView(historico ? "Nada no histórico" : "Nenhum favorito", systemImage: historico ? "clock" : "star").allowsHitTesting(false)
                }
            }
            .searchable(text: $busca, prompt: "Buscar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Lista", selection: $historico) {
                        Text("Favoritos").tag(false)
                        Text("Histórico").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                ToolbarItem(placement: .topBarLeading) {
                    if historico { Button("Limpar") { limpa = true }.disabled(c.historico.isEmpty) } else { EditButton() }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Pronto") { sai() } }
            }
            .confirmationDialog("Apagar todo o histórico?", isPresented: $limpa, titleVisibility: .visible) {
                Button("Apagar", role: .destructive) { c.esqueceTudo() }
                Button("Cancelar", role: .cancel) {}
            }
        }
    }

    private func linha(_ nome: String, _ url: URL, _ hora: String) -> some View {
        Button { aba.abre(url); sai() } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(nome).foregroundStyle(Cores.texto).lineLimit(1)
                    Text(Endereco.siteCurto(url)).font(.caption).foregroundStyle(Cores.apagado).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(hora).font(.caption.monospacedDigit()).foregroundStyle(Cores.apagado)
            }
        }
        .contextMenu {
            Button("Abrir em nova aba", systemImage: "plus.square.on.square") { abas.nova(privada: aba.privada, url: url); sai() }
            Button("Copiar link", systemImage: "doc.on.doc") { UIPasteboard.general.url = url }
        }
    }
}
