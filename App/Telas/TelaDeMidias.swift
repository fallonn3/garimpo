import Nucleo
import SwiftUI

/// Tudo o que foi achado na página, com miniatura: baixar, assistir, copiar o link real e abrir em outra aba.
struct TelaDeMidias: View {
    @Environment(\.dismiss) private var sai
    let aba: Aba
    @State private var copiado = false
    @State private var vitrine = Vitrine()
    @State private var mostraResto = false
    @State private var fotos = false

    var body: some View {
        let principais = aba.achados.principais, resto = aba.achados.resto
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Mostrar", selection: $fotos) {
                    Text("Vídeos e áudios").tag(false)
                    Text(aba.fotos.isEmpty ? "Fotos" : "Fotos (\(aba.fotos.count))").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16).padding(.top, 8)
                if fotos { GaleriaDeFotos(aba: aba) { sai() } } else { videos(principais, resto) }
            }
            .background(Cores.fundo)
            .task { aba.pedeFotos() }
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

    private func videos(_ principais: [Midia], _ resto: [Midia]) -> some View {
            ScrollView {
                LazyVStack(spacing: 14) {
                    if aba.achados.temProtecao {
                        nota("lock.fill", "Mídia protegida", "Esta página usa DRM. O Garimpo não baixa esse vídeo.")
                    }
                    if aba.achados.direta && principais.isEmpty {
                        nota("dot.radiowaves.left.and.right", "Transmissão direta", "Esta live chega direto na página, por uma conexão contínua, e não tem um link que dê para copiar.")
                    } else if aba.achados.montadoPelaPagina && principais.isEmpty {
                        nota("puzzlepiece.fill", "Vídeo montado pela página", "O site junta os pedaços por conta própria e não mostrou o link original. Dê play e espere alguns segundos: às vezes ele aparece.")
                    }
                    if principais.isEmpty && !aba.achados.temProtecao && aba.gravacao == nil && (aba.achados.direta || aba.achados.montadoPelaPagina) {
                        Button { sai(); aba.gravaDaPagina() } label: {
                            Label("Gravar o que está tocando", systemImage: "record.circle").font(.headline).foregroundStyle(Cores.fundo)
                                .frame(maxWidth: .infinity, minHeight: 50).background(Cores.ouro, in: Capsule())
                        }
                        .buttonStyle(BotaoVivo())
                    }
                    ForEach(principais) { cartao($0) }
                    if !resto.isEmpty {
                        Button { withAnimation(.garimpo) { mostraResto.toggle() } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Outros achados: \(resto.count)").font(.subheadline.weight(.semibold)).foregroundStyle(Cores.texto)
                                    Text("Clipes curtos, pedaços e links não confirmados").font(.caption).foregroundStyle(Cores.apagado)
                                }
                                Spacer()
                                Image(systemName: "chevron.down").rotationEffect(.degrees(mostraResto ? 180 : 0)).foregroundStyle(Cores.apagado)
                            }
                            .padding(14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(BotaoVivo())
                        if mostraResto { ForEach(resto) { cartao($0) } }
                    }
                }
                .padding(16)
            }
            .overlay {
                if aba.achados.vazio {
                    ContentUnavailableView("Nada por enquanto", systemImage: "play.square.stack", description: Text("Dê play no vídeo ou no áudio da página e abra aqui de novo."))
                }
            }
    }

    private func cartao(_ m: Midia) -> some View {
        CartaoDeMidia(aba: aba, midia: m, vitrine: vitrine) { sai() }
    }

    private func nota(_ icone: String, _ titulo: String, _ texto: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icone).foregroundStyle(Cores.alerta)
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo).font(.subheadline.bold()).foregroundStyle(Cores.texto)
                Text(texto).font(.footnote).foregroundStyle(Cores.apagado)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Cores.cartao, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Imagem do vídeo com as etiquetas por cima.
struct MiniaturaDeMidia: View {
    let aba: Aba
    let midia: Midia
    let vitrine: Vitrine
    var pequena = false

    var body: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .background(Cores.campo)
            .overlay {
                if let f = vitrine.fotos[midia.id] {
                    Image(uiImage: f).resizable().scaledToFill().transition(.opacity)
                } else if vitrine.vendo.contains(midia.id) {
                    ProgressView()
                } else {
                    Image(systemName: midia.protegida ? "lock.fill" : midia.tipo == .audio ? "waveform" : "play.fill")
                        .font(.system(size: pequena ? 18 : 34))
                        .foregroundStyle(midia.protegida ? Cores.alerta : Cores.ouro)
                }
            }
            .overlay(alignment: .topLeading) {
                if midia.aoVivo {
                    HStack(spacing: 4) {
                        Circle().fill(.white).frame(width: 6, height: 6)
                        Text("AO VIVO")
                    }
                    .font(.system(size: pequena ? 8 : 11, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(Color(red: 0.78, green: 0.1, blue: 0.12), in: Capsule())
                    .padding(pequena ? 4 : 10)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !midia.aoVivo && midia.duracao > 0 {
                    Text(Midia.tempo(midia.duracao))
                        .font(.system(size: pequena ? 9 : 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(pequena ? 4 : 10)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: pequena ? 10 : 16, style: .continuous))
            .animation(.easeOut(duration: 0.25), value: vitrine.fotos[midia.id] != nil)
            .task(id: midia.id) { await vitrine.olha(midia, na: aba) }
            .accessibilityHidden(true)
    }
}

private struct CartaoDeMidia: View {
    let aba: Aba
    let midia: Midia
    let vitrine: Vitrine
    let sai: () -> Void

    private var toca: Bool { !midia.protegida && midia.tipo != .dash }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { assiste() } label: {
                MiniaturaDeMidia(aba: aba, midia: midia, vitrine: vitrine)
                    .overlay {
                        if toca && vitrine.fotos[midia.id] != nil {
                            Image(systemName: "play.fill").font(.system(size: 22)).foregroundStyle(.white)
                                .frame(width: 54, height: 54).background(.black.opacity(0.5), in: Circle())
                        }
                    }
            }
            .buttonStyle(BotaoVivo())
            .disabled(!toca)
            .accessibilityLabel("Assistir: \(nome)")

            VStack(alignment: .leading, spacing: 3) {
                Text(nome).font(.headline).foregroundStyle(Cores.texto).lineLimit(2)
                Text([tipo, midia.detalhes, Endereco.siteCurto(midia.url)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Cores.apagado).lineLimit(2)
                if vitrine.mudos.contains(midia.id) {
                    Text("Este link não abriu fora da página.").font(.caption).foregroundStyle(Cores.alerta)
                }
                if midia.tipo == .dash {
                    Text("Formato DASH: o iPhone não toca nem baixa.").font(.caption).foregroundStyle(Cores.alerta)
                }
            }
            if !midia.protegida { acoes }
        }
        .padding(12)
        .background(Cores.cartao, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var nome: String { midia.titulo.isEmpty ? aba.nome : midia.titulo }
    private var tipo: String { midia.tipo == .hls && midia.aoVivo ? "Transmissão" : midia.tipo.nome }

    private var acoes: some View {
        HStack(spacing: 8) {
            if midia.aoVivo && toca {
                Button { assiste() } label: { principal("Assistir", "play.fill") }.buttonStyle(BotaoVivo())
            } else if midia.tipo == .hls {
                NavigationLink { TelaDeQualidade(aba: aba, midia: midia, terminou: sai) } label: { principal("Baixar", "arrow.down") }.buttonStyle(BotaoVivo())
            } else if toca {
                Button { aba.baixa(midia); sai() } label: { principal("Baixar", "arrow.down") }.buttonStyle(BotaoVivo())
            }
            if midia.aoVivo && midia.tipo == .hls {
                Button { aba.grava(midia); sai() } label: { redondo("record.circle") }.buttonStyle(BotaoVivo()).accessibilityLabel("Gravar ao vivo")
            }
            Button { aba.copiaLink(midia); sai() } label: { redondo("doc.on.doc") }.buttonStyle(BotaoVivo()).accessibilityLabel("Copiar link real")
            if toca {
                Button { sai(); aba.abreEmOutraAba(midia) } label: { redondo("plus.square.on.square") }.buttonStyle(BotaoVivo()).accessibilityLabel("Abrir em outra aba")
            }
            ShareLink(item: midia.url) { redondo("square.and.arrow.up") }.buttonStyle(BotaoVivo()).accessibilityLabel("Compartilhar link")
        }
    }

    private func principal(_ texto: String, _ icone: String) -> some View {
        Label(texto, systemImage: icone)
            .font(.subheadline.bold())
            .foregroundStyle(Cores.fundo)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Cores.ouro, in: Capsule())
    }

    private func redondo(_ icone: String) -> some View {
        Image(systemName: icone)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Cores.texto)
            .frame(width: 46, height: 46)
            .background(Cores.campo, in: Circle())
    }

    private func assiste() {
        sai()
        aba.tocaDepois(midia)
    }
}
