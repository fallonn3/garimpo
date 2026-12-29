import SwiftUI

/// Atalho da tela inicial. Usa a letra do site, nunca o logotipo.
struct Atalho: Identifiable {
    let nome: String
    let endereco: String
    var id: String { endereco }
    var url: URL? { URL(string: endereco) }

    // Na etapa 2 você poderá trocar estes
    static let padrao = [
        Atalho(nome: "Google", endereco: "https://www.google.com"),
        Atalho(nome: "YouTube", endereco: "https://m.youtube.com"),
        Atalho(nome: "Wikipédia", endereco: "https://pt.wikipedia.org"),
        Atalho(nome: "Archive", endereco: "https://archive.org"),
        Atalho(nome: "Pexels", endereco: "https://www.pexels.com/pt-br/videos/"),
        Atalho(nome: "Reddit", endereco: "https://www.reddit.com"),
        Atalho(nome: "G1", endereco: "https://g1.globo.com"),
        Atalho(nome: "GitHub", endereco: "https://github.com"),
    ]
}

struct Inicio: View {
    @Environment(Abas.self) private var abas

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
                .padding(.top, 72)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 20) {
                    ForEach(Atalho.padrao) { a in
                        Button { if let u = a.url { abas.atual.abre(u) } } label: {
                            VStack(spacing: 7) {
                                Text(a.nome.prefix(1))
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
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
        .background(Cores.fundo)
    }
}
