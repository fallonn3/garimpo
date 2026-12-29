import Nucleo
import Photos
import QuickLook
import SwiftUI

struct TelaDeDownloads: View {
    @Environment(\.dismiss) private var sai
    let aba: Aba
    @State private var busca = ""
    @State private var filtro: Categoria?
    @State private var vendo: URL?
    @State private var pedeLink = false
    @State private var link = ""
    @State private var recado: String?

    private var baixador: Baixador { .shared }

    private var prontos: [Item] {
        baixador.itens.filter {
            $0.estado == .pronto && (filtro == nil || $0.categoria == filtro)
                && (busca.isEmpty || $0.nome.localizedCaseInsensitiveContains(busca))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !baixador.andando.isEmpty {
                    Section("Em andamento") {
                        ForEach(baixador.andando) { LinhaAndando(item: $0) }
                            .onDelete { apaga($0, de: baixador.andando) }
                    }
                    .listRowBackground(Cores.cartao)
                }
                if baixador.itens.contains(where: { $0.estado == .pronto }) {
                    Section("No iPhone") {
                        Picker("Tipo", selection: $filtro) {
                            Text("Todos").tag(Categoria?.none)
                            ForEach(Categoria.allCases) { Text($0.nome).tag(Categoria?.some($0)) }
                        }
                        ForEach(prontos) { i in
                            Button { abre(i) } label: { LinhaPronta(item: i) }
                                .contextMenu { menu(i) }
                        }
                        .onDelete { apaga($0, de: prontos) }
                    }
                    .listRowBackground(Cores.cartao)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Cores.fundo)
            .overlay {
                if baixador.itens.isEmpty {
                    ContentUnavailableView("Nenhum download", systemImage: "arrow.down.circle", description: Text("Segure o dedo num vídeo, numa foto ou num link para baixar."))
                }
            }
            .searchable(text: $busca, prompt: "Buscar nos downloads")
            .navigationTitle("Downloads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Baixar por link", systemImage: "link.badge.plus") { pedeLink = true } }
                ToolbarItem(placement: .topBarTrailing) { Button("Pronto") { sai() } }
            }
            .alert("Baixar por link", isPresented: $pedeLink) {
                TextField("https://", text: $link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Baixar", action: baixaLink)
                Button("Cancelar", role: .cancel) { link = "" }
            }
            .alert(recado ?? "", isPresented: Binding(get: { recado != nil }, set: { if !$0 { recado = nil } })) { Button("OK") {} }
            .quickLookPreview($vendo)
        }
    }

    private func baixaLink() {
        let t = link.trimmingCharacters(in: .whitespacesAndNewlines)
        link = ""
        guard let u = URL(string: t), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host != nil else {
            recado = "Cole um link que comece com http:// ou https://"
            return
        }
        let hls = u.pathExtension.lowercased() == "m3u8"
        Task { Baixador.shared.adiciona(await aba.pedido(u, hls: hls)) }
    }

    private func abre(_ i: Item) {
        guard let a = i.arquivo, FileManager.default.fileExists(atPath: a.path) else {
            recado = "Este arquivo não está mais no iPhone."
            return
        }
        // O player do iPhone não abre estes; o QuickLook também não, mas mostra as opções
        let final = a.pathExtension.lowercased()
        if (i.categoria == .video || i.categoria == .audio), !["mkv", "avi", "webm", "ogg", "opus"].contains(final) {
            Tocador.shared.toca(i)
        } else {
            vendo = a
        }
    }

    @ViewBuilder
    private func menu(_ i: Item) -> some View {
        if let a = i.arquivo, !i.hls {
            ShareLink(item: a) { Label("Compartilhar ou AirDrop", systemImage: "square.and.arrow.up") }
            if i.categoria == .imagem || ["mp4", "mov", "m4v"].contains(a.pathExtension.lowercased()) {
                Button("Salvar em Fotos", systemImage: "photo.badge.plus") { salvaEmFotos(i, a) }
            }
        }
        Button("Copiar link de origem", systemImage: "doc.on.doc") { UIPasteboard.general.url = i.url }
        Button("Apagar", systemImage: "trash", role: .destructive) { baixador.apaga(i.id) }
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

    private func apaga(_ quais: IndexSet, de lista: [Item]) {
        quais.map { lista[$0].id }.forEach { baixador.apaga($0) }
    }
}

private struct LinhaAndando: View {
    let item: Item

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.nome).font(.subheadline.weight(.semibold)).foregroundStyle(Cores.texto).lineLimit(1)
                if item.estado != .falhou {
                    ProgressView(value: item.parte).tint(item.estado == .baixando ? Cores.ouro : Cores.apagado)
                }
                Text(situacao)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(item.estado == .falhou ? Cores.alerta : Cores.apagado)
            }
            Button {
                item.estado == .baixando || item.estado == .fila ? Baixador.shared.pausa(item.id) : Baixador.shared.continua(item.id)
            } label: {
                Image(systemName: item.estado == .falhou ? "arrow.clockwise" : item.estado == .pausado ? "play.fill" : "pause.fill")
                    .foregroundStyle(Cores.ouro)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(item.estado == .falhou ? "Tentar de novo" : item.estado == .pausado ? "Continuar" : "Pausar")
        }
    }

    private var situacao: String {
        func b(_ n: Int64) -> String { n.formatted(.byteCount(style: .file)) }
        var partes: [String] = []
        switch item.estado {
        case .fila: return "Na fila"
        case .falhou: return item.erro ?? "Não deu certo"
        case .pausado: partes.append("Pausado")
        default: break
        }
        if item.total > 0 { partes.append("\(b(item.bytes)) de \(b(item.total))") } else if item.bytes > 0 { partes.append(b(item.bytes)) }
        if item.hls || item.total > 0 { partes.append("\(Int(item.parte * 100))%") }
        if let v = Baixador.shared.velocidade[item.id], v > 0 { partes.append("\(b(Int64(v)))/s") }
        return partes.isEmpty ? "Começando…" : partes.joined(separator: " · ")
    }
}

private struct LinhaPronta: View {
    let item: Item

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icone)
                .foregroundStyle(Cores.ouro)
                .frame(width: 42, height: 42)
                .background(Cores.campo, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.nome).font(.subheadline.weight(.semibold)).foregroundStyle(Cores.texto).lineLimit(2)
                Text([item.bytes > 0 ? item.bytes.formatted(.byteCount(style: .file)) : "", item.criado.formatted(date: .abbreviated, time: .shortened)]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(Cores.apagado)
            }
        }
    }

    private var icone: String {
        switch item.categoria {
        case .video: return "play.fill"
        case .audio: return "waveform"
        case .imagem: return "photo"
        case .outro: return "doc.fill"
        }
    }
}
