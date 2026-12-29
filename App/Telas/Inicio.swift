import SwiftUI

/// Tela inicial: os favoritos são os atalhos. Usa a letra do site, nunca o logotipo.
struct Inicio: View {
    @Environment(Abas.self) private var abas
    @State private var editando: Favorito?
    @State private var nome = ""

    var body: some View {
        let privada = abas.atual.privada
        ScrollView {
            VStack(spacing: 30) {
                VStack(spacing: 8) {
                    if privada {
                        Image(systemName: "eye.slash.fill").font(.system(size: 34)).foregroundStyle(Cores.privado)
                    }
                    Text(privada ? "Aba privada" : "Garimpo")
                        .font(.system(size: 36, weight: .heavy, design: .rounded))
                        .foregroundStyle(privada ? Cores.privado : Cores.ouro)
                    if privada {
                        Text("Nada fica guardado no iPhone. Os cookies somem quando você fecha a última aba privada. O site e a sua internet ainda veem a visita.")
                            .font(.subheadline)
                            .foregroundStyle(Cores.apagado)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.top, 48)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 20) {
                    ForEach(Caderno.shared.favoritos) { a in
                        Button { abas.atual.abre(a.url) } label: {
                            VStack(spacing: 7) {
                                Text(a.nome.prefix(1).uppercased())
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                    .foregroundStyle(Cores.destaque(privada))
                                    .frame(width: 60, height: 60)
                                    .background(Cores.cartao, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                Text(a.nome)
                                    .font(.caption)
                                    .foregroundStyle(Cores.texto)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(BotaoVivo())
                        .contextMenu {
                            Button("Abrir em nova aba", systemImage: "plus.square.on.square") { abas.nova(privada: privada, url: a.url) }
                            Button("Renomear", systemImage: "pencil") { nome = a.nome; editando = a }
                            Button("Tirar", systemImage: "trash", role: .destructive) { Caderno.shared.alterna(a.url, nome: a.nome) }
                        }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
        .background(Cores.fundo)
        .alert("Nome do atalho", isPresented: Binding(get: { editando != nil }, set: { if !$0 { editando = nil } })) {
            let e = editando
            TextField("Nome", text: $nome)
            Button("OK") {
                if let i = Caderno.shared.favoritos.firstIndex(where: { $0.id == e?.id }), !nome.isEmpty { Caderno.shared.favoritos[i].nome = nome }
            }
            Button("Cancelar", role: .cancel) {}
        }
    }
}
