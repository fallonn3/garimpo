import Nucleo
import SwiftUI

/// Todas as fotos da página, para escolher e baixar de uma vez.
struct GaleriaDeFotos: View {
    let aba: Aba
    let terminou: () -> Void
    @State private var escolhidas: Set<String> = []
    @State private var soGrandes = false
    @State private var procurando = false
    @State private var agente: String?

    private var fotos: [Foto] { soGrandes ? aba.fotos.filter { max($0.largura, $0.altura) >= 500 } : aba.fotos }

    var body: some View {
        let fotos = fotos
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    pilula(escolhidas.count == fotos.count && !fotos.isEmpty ? "Limpar" : "Escolher todas", "checkmark.circle", false) {
                        escolhidas = escolhidas.count == fotos.count ? [] : Set(fotos.map(\.id))
                    }
                    pilula("Só grandes", "arrow.up.left.and.arrow.down.right", soGrandes) { soGrandes.toggle(); escolhidas = [] }
                    pilula(procurando ? "Rolando…" : "Achar mais", "arrow.down.to.line", false) {
                        procurando = true
                        Task { await aba.procuraMaisFotos(); procurando = false }
                    }
                    .disabled(procurando)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(fotos) { f in
                        let marcada = escolhidas.contains(f.id)
                        Button { if escolhidas.remove(f.id) == nil { escolhidas.insert(f.id) } } label: {
                            Quadradinho(foto: f, agente: agente)
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: marcada ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 20, weight: .semibold))
                                        .foregroundStyle(marcada ? Cores.ouro : .white)
                                        .shadow(color: .black.opacity(0.5), radius: 3)
                                        .padding(6)
                                }
                                .overlay { if marcada { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Cores.ouro, lineWidth: 3) } }
                        }
                        .buttonStyle(BotaoVivo())
                        .accessibilityLabel("Foto \(f.urls[0].lastPathComponent)")
                        .accessibilityAddTraits(marcada ? .isSelected : [])
                    }
                }
                if fotos.isEmpty {
                    ContentUnavailableView("Nenhuma foto por aqui", systemImage: "photo.on.rectangle", description: Text("Toque em Achar mais para o Garimpo rolar a página até o fim."))
                        .padding(.top, 30)
                }
            }
            .padding(16)
        }
        .safeAreaInset(edge: .bottom) {
            if !escolhidas.isEmpty {
                Button {
                    aba.baixa(aba.fotos.filter { escolhidas.contains($0.id) })
                    terminou()
                } label: {
                    Label(escolhidas.count == 1 ? "Baixar 1 foto" : "Baixar \(escolhidas.count) fotos", systemImage: "arrow.down")
                        .font(.headline).foregroundStyle(Cores.fundo)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Cores.ouro, in: Capsule())
                }
                .buttonStyle(BotaoVivo())
                .padding(.horizontal, 16).padding(.bottom, 10)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.garimpo, value: escolhidas.isEmpty)
        .sensoryFeedback(.selection, trigger: escolhidas)
        .task { if let u = aba.url { agente = await aba.pedido(u).agente } }
    }

    private func pilula(_ texto: String, _ icone: String, _ ligada: Bool, _ faz: @escaping () -> Void) -> some View {
        Button(action: faz) {
            Label(texto, systemImage: icone).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(ligada ? Cores.fundo : Cores.texto)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(ligada ? Cores.ouro : Cores.campo, in: Capsule())
        }
        .buttonStyle(BotaoVivo())
    }
}

private struct Quadradinho: View {
    let foto: Foto
    let agente: String?
    @State private var imagem: UIImage?
    @State private var tamanho = ""

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .background(Cores.campo)
            .overlay {
                if let imagem { Image(uiImage: imagem).resizable().scaledToFill() } else { Image(systemName: "photo").foregroundStyle(Cores.apagado) }
            }
            .overlay(alignment: .bottomLeading) {
                if !tamanho.isEmpty {
                    Text(tamanho).font(.system(size: 9, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.black.opacity(0.65), in: Capsule()).padding(5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .task(id: foto.id) {
                // A versão da tela basta para a miniatura; a maior só é procurada ao baixar
                guard imagem == nil, let d = await MelhorFoto.carrega(foto.urls.last ?? foto.urls[0], agente: agente, pagina: foto.pagina) else { return }
                let (i, t) = await Task.detached { (MelhorFoto.miniatura(d, lado: 300), MelhorFoto.tamanho(d)) }.value
                imagem = i
                if let t { tamanho = "\(max(t.0, foto.largura))×\(max(t.1, foto.altura))" }
            }
    }
}
