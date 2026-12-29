import Nucleo
import SwiftUI

/// Digitar endereço ou busca. O campo fica onde a pessoa deixou o endereço: em cima ou embaixo.
struct TelaDeBusca: View {
    @Environment(Abas.self) private var abas
    @State private var texto = ""
    @FocusState private var foco: Bool

    private var embaixo: Bool { Preferencias.shared.atual.enderecoEmbaixo }

    private var abertas: [Aba] {
        let t = texto.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return [] }
        // Não mistura: aba privada não aparece na busca de uma normal, nem o contrário
        return Array(abas.de(privada: abas.atual.privada).filter {
            $0 !== abas.atual && $0.url != nil
                && ($0.nome.localizedCaseInsensitiveContains(t) || ($0.url?.absoluteString.localizedCaseInsensitiveContains(t) ?? false))
        }.prefix(4))
    }

    private var sugestoes: [Sugestao] {
        let t = texto.trimmingCharacters(in: .whitespaces)
        // O endereço da própria página já vem escrito: não sugere em cima dele
        return t.isEmpty || t == abas.atual.url?.absoluteString ? [] : Caderno.shared.sugere(t)
    }

    var body: some View {
        VStack(spacing: 0) {
            if embaixo { lista; campo } else { campo; lista }
        }
        .background(Cores.fundo.ignoresSafeArea())
        .onAppear {
            // Só mostra o endereço se for uma página de verdade
            if let u = abas.atual.url, u.scheme != "about" { texto = u.absoluteString }
            foco = true
        }
        .task {
            // Já deixa tudo selecionado, para digitar por cima
            try? await Task.sleep(for: .milliseconds(250))
            UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
        }
    }

    private var campo: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Cores.apagado)
                TextField("Buscar ou digitar endereço", text: $texto)
                    .focused($foco)
                    .keyboardType(.webSearch)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .foregroundStyle(Cores.texto)
                    .onSubmit { vai(texto) }
                if texto.isEmpty {
                    // Botão da Apple: cola sem mostrar aquele pedido de permissão
                    PasteButton(payloadType: String.self) { itens in
                        guard let t = itens.first else { return }
                        // Sem mexer em `texto`: isso trocaria este botão por outro bem na hora de a tela sair
                        Task { @MainActor in vai(t) }
                    }
                    .labelStyle(.iconOnly)
                    .buttonBorderShape(.capsule)
                } else {
                    Button { texto = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Cores.apagado)
                            .frame(width: 36, height: 44)
                    }
                    .accessibilityLabel("Limpar")
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 50)
            .background(Cores.campo, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            Button("Cancelar", action: fecha)
                .foregroundStyle(Cores.destaque(abas.atual.privada))
        }
        .padding(12)
    }

    private var lista: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(abertas) { a in
                    Button {
                        abas.seleciona(a)
                        fecha()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "square.on.square").foregroundStyle(Cores.destaque(a.privada))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.nome).foregroundStyle(Cores.texto).lineLimit(1)
                                Text("Ir para a aba aberta").font(.caption).foregroundStyle(Cores.apagado)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .background(Cores.cartao, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(BotaoVivo())
                }
                ForEach(sugestoes) { s in
                    Button {
                        abas.atual.abre(s.url)
                        fecha()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: s.favorito ? "star.fill" : "clock").foregroundStyle(s.favorito ? Cores.ouro : Cores.apagado)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.nome).foregroundStyle(Cores.texto).lineLimit(1)
                                Text(s.url.absoluteString).font(.caption).foregroundStyle(Cores.apagado).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .background(Cores.cartao, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(BotaoVivo())
                }
            }
            .padding(16)
        }
        .defaultScrollAnchor(embaixo ? .bottom : .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: fecha)
    }

    private func vai(_ texto: String) {
        guard !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        abas.vai(texto)
        fecha()
    }

    private func fecha() {
        foco = false
        // Sem animação: se ela for interrompida, a tela fica presa por cima de tudo e nada mais responde
        abas.buscando = false
    }
}
