import Nucleo
import SwiftUI

/// Menu do "tocar e segurar": vídeo, foto e link que estavam embaixo do dedo.
struct TelaDeToque: View {
    @Environment(Abas.self) private var abas
    @Environment(\.dismiss) private var sai
    let aba: Aba
    let toque: Toque
    @State private var vitrine = Vitrine()

    var body: some View {
        let midias = aba.midias(de: toque)
        NavigationStack {
            List {
                ForEach(midias) { m in
                    Section(m.tipo == .audio ? "Áudio" : "Vídeo") {
                        HStack(spacing: 12) {
                            MiniaturaDeMidia(aba: aba, midia: m, vitrine: vitrine, pequena: true).frame(width: 112)
                            Text([m.titulo.isEmpty ? aba.nome : m.titulo, m.detalhes].filter { !$0.isEmpty }.joined(separator: "\n"))
                                .font(.subheadline)
                                .foregroundStyle(Cores.apagado)
                                .lineLimit(3)
                        }
                        AcoesDeMidia(aba: aba, midia: m) { sai() }
                    }
                }
                if toque.temVideo && midias.isEmpty {
                    Section("Vídeo") {
                        Text(aba.achados.direta ? "Esta live vai direto do servidor para a página (WebRTC) e não tem link."
                             : aba.achados.temProtecao
                             ? "Este vídeo é protegido (DRM). O Garimpo não baixa."
                             : "O site ainda não mostrou o link deste vídeo. Dê play, espere alguns segundos e segure de novo.")
                            .foregroundStyle(Cores.apagado)
                    }
                }
                if let i = toque.imagem {
                    Section("Imagem") {
                        acao("Baixar imagem", "arrow.down.circle.fill") { aba.baixa(i, categoria: .imagem, pagina: toque.pagina) }
                        copiar(i)
                        acao("Abrir em nova aba", "plus.square.on.square") { abas.nova(privada: aba.privada, url: i) }
                        ShareLink(item: i) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
                    }
                }
                if let l = toque.link {
                    Section {
                        acao("Abrir em nova aba", "plus.square.on.square") { abas.nova(privada: aba.privada, url: l) }
                        if !aba.privada { acao("Abrir em aba privada", "eye.slash") { abas.nova(privada: true, url: l) } }
                        acao("Baixar o arquivo do link", "arrow.down.circle") { aba.baixa(l, pagina: toque.pagina) }
                        copiar(l)
                        ShareLink(item: l) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
                    } header: { Text("Link") } footer: { Text(l.absoluteString).lineLimit(3) }
                }
            }
            .listRowBackground(Cores.cartao)
            .foregroundStyle(Cores.texto)
            .scrollContentBackground(.hidden)
            .background(Cores.fundo)
            .navigationTitle(Endereco.siteCurto(toque.pagina ?? aba.url))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fechar") { sai() } } }
        }
    }

    private func copiar(_ u: URL) -> some View {
        acao("Copiar link real", "doc.on.doc") {
            UIPasteboard.general.string = u.absoluteString
            aba.aviso = "Link copiado"
        }
    }

    private func acao(_ nome: String, _ icone: String, _ faz: @escaping () -> Void) -> some View {
        Button { sai(); faz() } label: { Label(nome, systemImage: icone) }
    }
}

/// Os botões de uma mídia, iguais no toque longo e na lista da página.
struct AcoesDeMidia: View {
    let aba: Aba
    let midia: Midia
    let terminou: () -> Void

    var body: some View {
        if midia.tipo == .dash {
            Text("Formato DASH: o iPhone não toca nem baixa. Às vezes o mesmo vídeo aparece aqui também em HLS ou MP4.").font(.footnote).foregroundStyle(Cores.apagado)
        } else if midia.aoVivo {
            Text("Ao vivo: dá para assistir, mas ainda não para gravar.").font(.footnote).foregroundStyle(Cores.apagado)
        } else if midia.tipo == .hls {
            NavigationLink { TelaDeQualidade(aba: aba, midia: midia, terminou: terminou) } label: {
                Label("Baixar", systemImage: "arrow.down.circle.fill").bold()
            }
        } else {
            Button { aba.baixa(midia); terminou() } label: { Label("Baixar", systemImage: "arrow.down.circle.fill").bold() }
        }
        if midia.tipo != .dash {
            Button { terminou(); aba.tocaDepois(midia) } label: { Label("Tocar no player", systemImage: "play.circle") }
            Button { terminou(); aba.abreEmOutraAba(midia) } label: { Label("Abrir em outra aba", systemImage: "plus.square.on.square") }
        }
        Button {
            aba.copiaLink(midia)
            terminou()
        } label: { Label("Copiar link real", systemImage: "doc.on.doc") }
        ShareLink(item: midia.url) { Label("Compartilhar link", systemImage: "square.and.arrow.up") }
    }
}

struct TelaDeQualidade: View {
    let aba: Aba
    let midia: Midia
    let terminou: () -> Void
    @State private var lista: [Qualidade]?
    @State private var mp4 = true

    var body: some View {
        List {
            Section {
                if !midia.cifrada {
                    Picker("Guardar como", selection: $mp4) {
                        Text("MP4").tag(true)
                        Text("Dentro do Garimpo").tag(false)
                    }
                    .pickerStyle(.segmented)
                }
            } footer: {
                Text(midia.cifrada
                     ? "Este vídeo é criptografado pelo site: fica dentro do Garimpo e toca sem internet, mas não vira arquivo."
                     : mp4 ? "Arquivo comum: vai para Fotos, AirDrop e cofre. Deixe o app aberto até terminar; se sair, ele continua quando você voltar."
                     : "Baixa mesmo com o app fechado e toca sem internet, mas não vira arquivo para compartilhar.")
            }
            .listRowBackground(Cores.cartao)
            Section {
                Button { aba.baixa(midia, mp4: mp4 && !midia.cifrada); terminou() } label: { Label("Melhor qualidade", systemImage: "sparkles").bold() }
                if let lista {
                    ForEach(lista) { q in
                        Button { aba.baixa(midia, banda: q.banda, mp4: mp4 && !midia.cifrada); terminou() } label: {
                            LabeledContent(q.nome) {
                                if let b = q.bytes(duracao: midia.duracao) { Text("até \(b.formatted(.byteCount(style: .file)))") }
                            }
                        }
                    }
                } else {
                    HStack { Text("Vendo as qualidades…"); Spacer(); ProgressView() }.foregroundStyle(Cores.apagado)
                }
            }
            .listRowBackground(Cores.cartao)
        }
        .foregroundStyle(Cores.texto)
        .scrollContentBackground(.hidden)
        .background(Cores.fundo)
        .navigationTitle("Qualidade")
        .task { lista = (try? await aba.qualidades(midia)) ?? [] }
    }
}
