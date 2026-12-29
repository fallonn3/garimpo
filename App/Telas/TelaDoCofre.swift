import AVFoundation
import Nucleo
import QuickLook
import SwiftUI

struct TelaDoCofre: View {
    private var cofre: Cofre { .shared }
    @State private var apagando: ItemDoCofre?

    var body: some View {
        Group {
            if cofre.aberto { lista } else { TelaTrancada(titulo: "Cofre trancado") { await cofre.abre() } }
        }
        .navigationTitle("Cofre")
        .navigationBarTitleDisplayMode(.inline)
        .background(Cores.fundo)
        .alert(cofre.erro ?? "", isPresented: Binding(get: { cofre.erro != nil }, set: { if !$0 { cofre.erro = nil } })) { Button("OK") {} }
        .quickLookPreview(Binding(get: { cofre.vendo }, set: { cofre.vendo = $0 }))
        // A foto e o player abrem por cima e também contam como "sumir": nesse caso segue aberto
        .onDisappear { if cofre.vendo == nil && !Tocador.shared.tocaDoCofre { cofre.fecha() } }
    }

    private var lista: some View {
        List {
            Section {
                ForEach(cofre.itens) { i in
                    Button { Task { await abre(i) } } label: {
                        LabeledContent { Text(i.bytes.formatted(.byteCount(style: .file))) } label: {
                            Label(i.nome, systemImage: i.categoria.icone).foregroundStyle(Cores.texto).lineLimit(1)
                        }
                    }
                    .swipeActions {
                        Button("Apagar", role: .destructive) { apagando = i }
                        Button("Tirar do cofre") { Task { await cofre.devolve(i) } }.tint(Cores.ouro)
                    }
                }
            } footer: {
                Text("Os arquivos são criptografados e só abrem com Face ID ou a senha do iPhone. Eles não entram no backup do app: se você apagar o Garimpo ou trocar de iPhone, o que está aqui se perde. Vídeo do cofre para de tocar quando você sai do app.")
            }
            .listRowBackground(Cores.cartao)
        }
        .scrollContentBackground(.hidden)
        .overlay {
            if cofre.itens.isEmpty { ContentUnavailableView("Cofre vazio", systemImage: "lock.open", description: Text("Nos downloads, segure um arquivo e escolha “Guardar no cofre”.")) }
            if cofre.trabalhando { ProgressView("Um instante…").padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous)) }
        }
        .confirmationDialog("Apagar do cofre? Não dá para desfazer.", isPresented: Binding(get: { apagando != nil }, set: { if !$0 { apagando = nil } }), titleVisibility: .visible) {
            Button("Apagar", role: .destructive) { if let a = apagando { cofre.apaga(a) } }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func abre(_ i: ItemDoCofre) async {
        guard let c = await cofre.copia(i) else { return }
        if i.categoria == .video || i.categoria == .audio {
            Tocador.shared.toca([Faixa(titulo: i.nome, video: AVURLAsset(url: c), soAudio: i.categoria == .audio, temporario: c)])
        } else {
            cofre.vendo = c
        }
    }
}

extension Categoria {
    var icone: String {
        switch self {
        case .video: return "play.fill"
        case .audio: return "waveform"
        case .imagem: return "photo"
        case .outro: return "doc.fill"
        }
    }
}
