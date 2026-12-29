import Nucleo
import SwiftUI

struct GradeDeAbas: View {
    @Environment(Abas.self) private var abas
    @State private var privadas = false
    @State private var confirmaFechar = false

    var body: some View {
        let lista = abas.de(privada: privadas)
        VStack(spacing: 0) {
            Picker("Tipo de aba", selection: $privadas.animation(.garimpo)) {
                Text("Abas").tag(false)
                Text("Privadas").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            ScrollViewReader { rolo in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 16) {
                        ForEach(lista) { a in
                            CartaoDeAba(aba: a, atual: a === abas.atual) {
                                abas.seleciona(a)
                                sai()
                            } fecha: {
                                withAnimation(.garimpo) { abas.fecha(a) }
                            }
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                    .padding(16)
                }
                .overlay { if lista.isEmpty { vazio } }
                .onAppear {
                    privadas = abas.atual.privada
                    rolo.scrollTo(abas.atual.id, anchor: .center)
                }
            }

            .overlay {
                if privadas && Tranca.shared.travaPrivadas {
                    TelaTrancada(titulo: "Abas privadas trancadas") { await Tranca.shared.abrePrivadas() }
                }
            }

            HStack {
                Button("Fechar todas") { confirmaFechar = true }
                    .disabled(lista.isEmpty)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    abas.nova(privada: privadas)
                    sai()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Cores.fundo)
                        .frame(width: 54, height: 54)
                        .background(Cores.destaque(privadas), in: Circle())
                }
                .buttonStyle(BotaoVivo())
                .accessibilityLabel(privadas ? "Nova aba privada" : "Nova aba")
                Button("Pronto", action: sai)
                    .bold()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .foregroundStyle(Cores.destaque(privadas))
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .background(Cores.fundo.ignoresSafeArea())
        .confirmationDialog(privadas ? "Fechar todas as abas privadas?" : "Fechar todas as abas?", isPresented: $confirmaFechar, titleVisibility: .visible) {
            Button("Fechar \(lista.count)", role: .destructive) {
                withAnimation(.garimpo) { abas.fechaTodas(privadas: privadas) }
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    private var vazio: some View {
        ContentUnavailableView(
            privadas ? "Nenhuma aba privada" : "Nenhuma aba aberta",
            systemImage: privadas ? "eye.slash" : "square.on.square",
            description: Text("Toque no + para abrir uma.")
        )
    }

    private func sai() { withAnimation(.garimpo) { abas.mostraGrade = false } }
}

private struct CartaoDeAba: View {
    let aba: Aba
    let atual: Bool
    let abre: () -> Void
    let fecha: () -> Void

    var body: some View {
        Button(action: abre) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .frame(height: 190)
                    .background(Cores.cartao)
                    .overlay(alignment: .top) {
                        if let foto = aba.miniatura {
                            Image(uiImage: foto).resizable().scaledToFill()
                        }
                    }
                    .overlay {
                        if aba.miniatura == nil {
                            Text(Endereco.siteCurto(aba.url).prefix(1).uppercased())
                                .font(.system(size: 44, weight: .heavy, design: .rounded))
                                .foregroundStyle(Cores.destaque(aba.privada))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(atual ? Cores.destaque(aba.privada) : Cores.campo, lineWidth: atual ? 3 : 1)
                    }
                Text(aba.nome)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Cores.texto)
                    .lineLimit(1)
                    .padding(.horizontal, 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(BotaoVivo())
        .overlay(alignment: .topTrailing) {
            Button(action: fecha) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Cores.texto)
                    .frame(width: 28, height: 28)
                    .background(.regularMaterial, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Fechar \(aba.nome)")
        }
    }
}
