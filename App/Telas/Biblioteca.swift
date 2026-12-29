import AVFoundation
import Nucleo
import Photos
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Downloads em andamento, arquivos por pasta e o cofre.
struct Biblioteca: View {
    enum Ordem: String, CaseIterable { case recentes = "Mais recentes", nome = "Nome", tamanho = "Maiores" }

    @Environment(\.dismiss) private var sai
    let aba: Aba
    @State private var busca = ""
    @State private var filtro: Categoria?
    @State private var pasta: String?
    @AppStorage("biblioteca.ordem") private var ordem = Ordem.recentes
    @State private var vendo: URL?
    @State private var pergunta: Pergunta?
    @State private var texto = ""
    @State private var importa = false
    @State private var recado: String?
    @State private var escolhidos = Set<UUID>()
    @State private var modo = EditMode.inactive

    enum Pergunta: Equatable { case link, novaPasta([UUID]), nome(UUID) }

    private var b: Baixador { .shared }

    private var prontos: [Item] {
        let l = b.itens.filter {
            $0.estado == .pronto && (filtro == nil || $0.categoria == filtro) && (pasta == nil || $0.pasta == pasta)
                && (busca.isEmpty || $0.nome.localizedCaseInsensitiveContains(busca))
        }
        switch ordem {
        case .recentes: return l.sorted { $0.criado > $1.criado }
        case .nome: return l.sorted { $0.nome.localizedStandardCompare($1.nome) == .orderedAscending }
        case .tamanho: return l.sorted { $0.bytes > $1.bytes }
        }
    }

    var body: some View {
        NavigationStack {
            List(selection: $escolhidos) {
                Section { NavigationLink { TelaDoCofre() } label: { Label("Cofre", systemImage: "lock.fill") }.selectionDisabled() }
                    .listRowBackground(Cores.cartao)
                if b.itens.contains(where: { $0.estado == .pronto }) || !b.pastas.isEmpty {
                    Section {
                        ForEach(prontos) { i in
                            Button { if modo == .inactive { abre(i) } else if escolhidos.remove(i.id) == nil { escolhidos.insert(i.id) } } label: {
                                LinhaPronta(item: i, mostraPasta: pasta == nil).contentShape(Rectangle())
                            }
                                .buttonStyle(.plain)
                                .contextMenu { menu(i) }
                                .swipeActions {
                                    Button("Apagar", role: .destructive) { b.apaga(i.id) }
                                    if !i.hls { Button("Cofre") { Task { await cofre([i.id]) } }.tint(Cores.privado) }
                                }
                        }
                        if prontos.isEmpty { Text("Nada aqui com este filtro.").foregroundStyle(Cores.apagado) }
                    } header: { filtros }
                    .listRowBackground(Cores.cartao)
                }
            }
            .environment(\.editMode, $modo)
            .scrollContentBackground(.hidden)
            .background(Cores.fundo)
            .safeAreaInset(edge: .top, spacing: 0) { if !b.andando.isEmpty { andamento } }
            .overlay {
                if b.itens.isEmpty {
                    ContentUnavailableView("Nenhum download", systemImage: "arrow.down.circle", description: Text("Segure o dedo num vídeo, numa foto ou num link para baixar.")).allowsHitTesting(false)
                }
            }
            .searchable(text: $busca, prompt: "Buscar nos downloads")
            .navigationTitle("Downloads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { barra }
            .alert(titulo, isPresented: Binding(get: { pergunta != nil }, set: { if !$0 { pergunta = nil } })) {
                TextField(pergunta == .link ? "https://" : "Nome", text: $texto).textInputAutocapitalization(pergunta == .link ? .never : .sentences).autocorrectionDisabled()
                let p = pergunta
                Button("OK") { responde(p) }
                Button("Cancelar", role: .cancel) { texto = "" }
            }
            .alert(recado ?? "", isPresented: Binding(get: { recado != nil }, set: { if !$0 { recado = nil } })) { Button("OK") {} }
            .quickLookPreview($vendo)
            .fileImporter(isPresented: $importa, allowedContentTypes: [.item], allowsMultipleSelection: true) { r in
                let falhas = ((try? r.get()) ?? []).filter { !b.importa($0, move: false) }.count
                if falhas > 0 { recado = "\(falhas) arquivo(s) não entraram." }
            }
            .onAppear { b.sincroniza() }
        }
    }

    /// Fica fora da lista: a linha que some logo depois de "Parar e salvar" fazia a lista perder o toque seguinte.
    private var andamento: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Em andamento").font(.footnote.weight(.semibold)).foregroundStyle(Cores.apagado).padding(.leading, 16)
            // Até três cabem inteiros; com mais, rola aqui dentro
            if b.andando.count > 3 { ScrollView { andando }.frame(height: 260) } else { andando }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .background(Cores.fundo)
    }

    private var andando: some View {
        VStack(spacing: 0) {
            ForEach(b.andando) { i in
                LinhaAndando(item: i)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .contentShape(Rectangle())
                    .contextMenu { Button("Apagar", systemImage: "trash", role: .destructive) { b.apaga(i.id) } }
            }
        }
        .background(Cores.cartao, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var filtros: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Pasta", selection: $pasta) {
                        Text("Todas as pastas").tag(String?.none)
                        ForEach(b.pastas, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Button("Nova pasta", systemImage: "folder.badge.plus") { pergunta = .novaPasta([]) }
                    if let p = pasta { Button("Desfazer a pasta “\(p)”", systemImage: "folder.badge.minus", role: .destructive) { b.desfazPasta(p); pasta = nil } }
                } label: { ficha(pasta ?? "Pastas", "folder", pasta != nil) }
                ForEach(Categoria.allCases) { c in
                    Button { filtro = filtro == c ? nil : c } label: { ficha(c.nome, c.icone, filtro == c) }
                }
            }
        }
        .textCase(nil)
        .padding(.vertical, 4)
    }

    private func ficha(_ t: String, _ i: String, _ ligada: Bool) -> some View {
        Label(t, systemImage: i).font(.footnote.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 36)
            .foregroundStyle(ligada ? Cores.fundo : Cores.texto)
            .background(ligada ? Cores.ouro : Cores.campo, in: Capsule())
    }

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu("Mais", systemImage: "plus.circle") {
                Button("Baixar por link", systemImage: "link.badge.plus") { pergunta = .link }
                Button("Importar arquivos", systemImage: "square.and.arrow.down") { importa = true }
                Button("Nova pasta", systemImage: "folder.badge.plus") { pergunta = .novaPasta([]) }
                Section {
                    Button("Tocar tudo da lista", systemImage: "play.fill") { tocaLista(nil) }
                    Picker("Ordenar", selection: $ordem) { ForEach(Ordem.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.menu)
                    Button("Escolher vários", systemImage: "checkmark.circle") { modo = .active }
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Pronto") { if modo == .active { modo = .inactive; escolhidos = [] } else { sai() } }
        }
        if modo == .active {
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Apagar", systemImage: "trash", role: .destructive) { termina { $0.forEach { b.apaga($0) } } }
                Spacer()
                Menu("Mover", systemImage: "folder") { destinos(Array(escolhidos)) }
                Spacer()
                Button("Cofre", systemImage: "lock") { let q = Array(escolhidos); termina { _ in Task { await cofre(q) } } }
            }
        }
    }

    private func termina(_ faz: ([UUID]) -> Void) { faz(Array(escolhidos)); escolhidos = []; modo = .inactive }

    @ViewBuilder
    private func destinos(_ ids: [UUID]) -> some View {
        Button("Sem pasta") { ids.forEach { b.move($0, para: "") }; escolhidos = []; modo = .inactive }
        ForEach(b.pastas, id: \.self) { p in Button(p) { ids.forEach { b.move($0, para: p) }; escolhidos = []; modo = .inactive } }
        Button("Nova pasta…", systemImage: "folder.badge.plus") { pergunta = .novaPasta(ids) }
    }

    private var titulo: String {
        switch pergunta {
        case .link: return "Baixar por link"
        case .novaPasta: return "Nova pasta"
        case .nome: return "Novo nome"
        case nil: return ""
        }
    }

    private func responde(_ p: Pergunta?) {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        texto = ""
        switch p {
        case .link:
            guard let u = URL(string: t), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host != nil else {
                recado = "Cole um link que comece com http:// ou https://"
                return
            }
            Task {
                var p = await aba.pedido(u, hls: u.pathExtension.lowercased() == "m3u8")
                p.mp4 = p.hls
                b.adiciona(p)
            }
        case .novaPasta(let ids):
            if let n = b.criaPasta(t) { ids.forEach { b.move($0, para: n) }; pasta = n; escolhidos = []; modo = .inactive }
        case .nome(let id): if !t.isEmpty { b.renomeia(id, t) }
        case nil: break
        }
    }

    private func abre(_ i: Item) {
        guard let a = i.arquivo, FileManager.default.fileExists(atPath: a.path) else {
            recado = "Este arquivo não está mais no iPhone."
            return
        }
        // O player do iPhone não abre estes formatos
        if i.categoria == .video || i.categoria == .audio, !["mkv", "avi", "webm", "ogg", "opus"].contains(a.pathExtension.lowercased()) {
            tocaLista(i)
        } else {
            vendo = a
        }
    }

    /// A lista que está na tela vira a fila do player.
    private func tocaLista(_ i: Item?) {
        let l = prontos.filter { ($0.categoria == .video || $0.categoria == .audio) && !["mkv", "avi", "webm", "ogg", "opus"].contains(($0.nome as NSString).pathExtension.lowercased()) }
        let faixas = l.compactMap { x in x.arquivo.map { Faixa(titulo: x.nome, video: AVURLAsset(url: $0), soAudio: x.categoria == .audio) } }
        Tocador.shared.toca(faixas, de: l.firstIndex { $0.id == i?.id } ?? 0)
    }

    private func cofre(_ ids: [UUID]) async {
        if !Cofre.shared.aberto { await Cofre.shared.abre() }
        guard Cofre.shared.aberto else { recado = Cofre.shared.erro; Cofre.shared.erro = nil; return }
        var ficaram = 0
        for i in ids.compactMap({ b.item($0) }) { if i.hls { ficaram += 1 } else { await Cofre.shared.guarda(i) } }
        recado = Cofre.shared.erro ?? (ficaram > 0 ? "Vídeo salvo “Dentro do Garimpo” não vai para o cofre. Baixe em MP4 para guardar." : "Guardado no cofre")
        Cofre.shared.erro = nil
        Cofre.shared.fecha()
    }

    @ViewBuilder
    private func menu(_ i: Item) -> some View {
        if let a = i.arquivo, !i.hls {
            ShareLink(item: a) { Label("Compartilhar ou AirDrop", systemImage: "square.and.arrow.up") }
            if i.categoria == .imagem || ["mp4", "mov", "m4v"].contains(a.pathExtension.lowercased()) {
                Button("Salvar em Fotos", systemImage: "photo.badge.plus") { salvaEmFotos(i, a) }
            }
            Button("Guardar no cofre", systemImage: "lock") { Task { await cofre([i.id]) } }
        }
        Menu("Mover para", systemImage: "folder") { destinos([i.id]) }
        Button("Renomear", systemImage: "pencil") { texto = (i.nome as NSString).deletingPathExtension; pergunta = .nome(i.id) }
        if i.url.scheme != "about" { Button("Copiar link de origem", systemImage: "doc.on.doc") { UIPasteboard.general.url = i.url } }
        Button("Apagar", systemImage: "trash", role: .destructive) { b.apaga(i.id) }
    }

    private func salvaEmFotos(_ i: Item, _ a: URL) {
        let imagem = i.categoria == .imagem
        Task {
            do {
                try await PHPhotoLibrary.shared().performChanges { @Sendable in
                    _ = imagem ? PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: a) : PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: a)
                }
                recado = "Salvo em Fotos"
            } catch {
                recado = "Fotos não aceitou este arquivo. Confira a permissão em Ajustes, Garimpo."
            }
        }
    }
}

private struct LinhaAndando: View {
    let item: Item

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.nome).font(.subheadline.weight(.semibold)).foregroundStyle(Cores.texto).lineLimit(1)
                if gravando { ProgressView().progressViewStyle(.linear).tint(Cores.alerta) } else if item.estado != .falhou { ProgressView(value: item.parte).tint(item.estado == .baixando ? Cores.ouro : Cores.apagado) }
                Text(situacao).font(.caption.monospacedDigit()).foregroundStyle(item.estado == .falhou ? Cores.alerta : Cores.apagado)
            }
            if item.vivo == true && item.parte < 0.97 {
                Button { Baixador.shared.paraGravacao(item.id) } label: {
                    Image(systemName: "stop.fill").foregroundStyle(Cores.alerta).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Parar e salvar")
            }
            Button {
                item.estado == .baixando || item.estado == .fila ? Baixador.shared.pausa(item.id) : Baixador.shared.continua(item.id)
            } label: {
                Image(systemName: item.estado == .falhou ? "arrow.clockwise" : item.estado == .pausado ? "play.fill" : "pause.fill")
                    .foregroundStyle(Cores.ouro).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.estado == .falhou ? "Tentar de novo" : item.estado == .pausado ? "Continuar" : "Pausar")
            if item.estado == .falhou || item.estado == .pausado {
                Button { Baixador.shared.apaga(item.id) } label: {
                    Image(systemName: "xmark").foregroundStyle(Cores.apagado).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Cancelar download")
            }
        }
    }

    private var gravando: Bool { item.vivo == true && item.estado == .baixando && item.parte < 0.97 }

    private var situacao: String {
        func b(_ n: Int64) -> String { n.formatted(.byteCount(style: .file)) }
        var partes: [String] = []
        if gravando { return "Gravando · \(Midia.tempo(item.segundos ?? 0)) · \(b(item.bytes)) · deixe o app aberto" }
        switch item.estado {
        case .fila: return "Na fila"
        case .falhou: return item.erro ?? "Não deu certo"
        case .pausado: partes.append("Pausado")
        default: if item.mp4 && item.parte >= 0.97 { return "Montando o MP4…" }
        }
        if item.total > 0 { partes.append("\(b(item.bytes)) de \(b(item.total))") } else if item.bytes > 0 { partes.append(b(item.bytes)) }
        if item.hls || item.mp4 || item.total > 0 { partes.append("\(Int(item.parte * 100))%") }
        if let v = Baixador.shared.velocidade[item.id], v > 0 { partes.append("\(b(Int64(v)))/s") }
        return partes.isEmpty ? "Começando…" : partes.joined(separator: " · ")
    }
}

private struct LinhaPronta: View {
    let item: Item
    let mostraPasta: Bool

    var body: some View {
        HStack(spacing: 12) {
            Miniatura(item: item)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.nome).font(.subheadline.weight(.semibold)).foregroundStyle(Cores.texto).lineLimit(2)
                Text([mostraPasta ? item.pasta : "", item.bytes > 0 ? item.bytes.formatted(.byteCount(style: .file)) : "", item.criado.formatted(date: .abbreviated, time: .omitted)]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Cores.apagado)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Foto pequena do vídeo ou da imagem.
private struct Miniatura: View {
    let item: Item
    @State private var foto: UIImage?
    private static let guardadas = NSCache<NSString, UIImage>()

    var body: some View {
        ZStack {
            Cores.campo
            if let foto { Image(uiImage: foto).resizable().scaledToFill() } else { Image(systemName: item.categoria.icone).foregroundStyle(Cores.ouro) }
        }
        .frame(width: 56, height: 42)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
        .task(id: item.caminho) {
            guard foto == nil, let a = item.arquivo, item.categoria == .video || item.categoria == .imagem else { return }
            if let g = Self.guardadas.object(forKey: a.path as NSString) { foto = g; return }
            var nova: UIImage?
            if item.categoria == .imagem {
                nova = await UIImage(contentsOfFile: a.path)?.byPreparingThumbnail(ofSize: CGSize(width: 168, height: 126))
            } else {
                let g = AVAssetImageGenerator(asset: AVURLAsset(url: a))
                g.maximumSize = CGSize(width: 240, height: 240)
                g.appliesPreferredTrackTransform = true
                nova = (try? await g.image(at: CMTime(seconds: 2, preferredTimescale: 600)).image).map { UIImage(cgImage: $0) }
            }
            if let nova { Self.guardadas.setObject(nova, forKey: a.path as NSString); foto = nova }
        }
    }
}
