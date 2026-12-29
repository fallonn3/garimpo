import Nucleo
import SwiftUI

/// Tudo o que foi achado na página. Nesta etapa dá para ver, copiar e compartilhar o link real.
struct TelaDeMidias: View {
    @Environment(\.dismiss) private var sai
    let aba: Aba
    @State private var copiado = false

    var body: some View {
        NavigationStack {
            List {
                if aba.achados.temProtecao {
                    nota("lock.fill", "Mídia protegida", "Esta página usa DRM. O Garimpo não baixa esse vídeo.")
                }
                if aba.achados.montadoPelaPagina && aba.achados.midias.isEmpty {
                    nota("puzzlepiece.fill", "Vídeo montado pela página", "O site junta os pedaços por conta própria e não mostrou o link original. Dê play e espere alguns segundos: às vezes ele aparece.")
                }
                ForEach(aba.achados.midias) { m in
                    LinhaDeMidia(midia: m, tituloDaPagina: aba.nome) {
                        UIPasteboard.general.url = m.url
                        copiado.toggle()
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Cores.fundo)
            .overlay {
                if aba.achados.vazio {
                    ContentUnavailableView("Nada por enquanto", systemImage: "play.square.stack", description: Text("Dê play no vídeo ou no áudio da página e abra aqui de novo."))
                }
            }
            .navigationTitle("Mídias da página")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Copiar relatório", systemImage: "doc.on.clipboard") {
                        UIPasteboard.general.string = aba.relatorio
                        copiado.toggle()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Pronto") { sai() } }
            }
            .sensoryFeedback(.success, trigger: copiado)
        }
    }

    private func nota(_ icone: String, _ titulo: String, _ texto: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icone).foregroundStyle(Cores.alerta)
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo).font(.subheadline.bold()).foregroundStyle(Cores.texto)
                Text(texto).font(.footnote).foregroundStyle(Cores.apagado)
            }
        }
        .listRowBackground(Cores.cartao)
    }
}

private struct LinhaDeMidia: View {
    let midia: Midia
    let tituloDaPagina: String
    let copia: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: midia.protegida ? "lock.fill" : midia.tipo == .audio ? "waveform" : "play.fill")
                .foregroundStyle(midia.protegida ? Cores.alerta : Cores.ouro)
                .frame(width: 42, height: 42)
                .background(Cores.campo, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(midia.titulo.isEmpty ? tituloDaPagina : midia.titulo)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Cores.texto)
                    .lineLimit(2)
                Text([midia.tipo.nome, midia.detalhes, Endereco.siteCurto(midia.url)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Cores.apagado)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if !midia.protegida {
                Menu {
                    Button("Copiar link real", systemImage: "doc.on.doc", action: copia)
                    ShareLink(item: midia.url) { Label("Compartilhar link", systemImage: "square.and.arrow.up") }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(Cores.texto)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Opções da mídia")
            }
        }
        .listRowBackground(Cores.cartao)
    }
}
