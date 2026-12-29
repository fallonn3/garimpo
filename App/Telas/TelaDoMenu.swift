import SwiftUI

/// Menu do navegador: tudo à vista, sem rolar.
struct TelaDoMenu: View {
    @Environment(Abas.self) private var abas
    let aba: Aba
    @Binding var folha: TelaNavegador.Folha?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 10) {
                    bloco("Nova aba", "plus.square") { abas.nova(privada: false) }
                    bloco("Aba privada", "eye.slash") { abas.nova(privada: true) }
                    outra("Favoritos", "star.fill", .caderno)
                    outra("Ajustes", "gearshape", .ajustes)
                }
                if let url = aba.url {
                    let favorito = Caderno.shared.ehFavorito(url)
                    grupo {
                        linha(favorito ? "Tirar dos favoritos" : "Favoritar", favorito ? "star.slash" : "star") { Caderno.shared.alterna(url, nome: aba.nome) }
                        ShareLink(item: url) { rotulo("Compartilhar", "square.and.arrow.up") }
                        linha("Copiar link", "doc.on.doc") { UIPasteboard.general.url = url; aba.aviso = "Link copiado" }
                    }
                    grupo {
                        if aba.podeAvancar { linha("Avançar", "chevron.right") { aba.avanca() } }
                        linha(aba.mira ? "Desligar a mira" : "Mira: tocar captura", "scope") { aba.alternaMira() }
                        linha("Bloquear item da página", "eraser") { aba.alternaBloqueio() }
                        let livre = Preferencias.shared.atual.semCadastro
                        linha(livre ? "Voltar a mostrar aviso de cadastro" : "Tirar aviso de cadastro", livre ? "person.crop.circle" : "person.crop.circle.badge.xmark") {
                            Preferencias.shared.atual.semCadastro = !livre
                            // O que já foi tirado só volta com a página nova
                            if livre { aba.recarrega() }
                            aba.aviso = livre ? "Avisos de cadastro voltaram" : "Modo livre ligado: avisos de cadastro somem sozinhos"
                        }
                        linha("Modo leitura", "doc.plaintext") { Task { await aba.abreLeitura() } }
                        linha(aba.traduzida ? "Ver original" : "Traduzir página", "character.bubble") { aba.traduz() }
                        linha("Encontrar na página", "magnifyingglass") { aba.procura() }
                        linha(aba.computador ? "Versão de celular" : "Versão de computador", "desktopcomputer") { aba.alternaComputador() }
                        linha("Salvar em PDF", "doc.richtext") { Task { await aba.salvaPDF() } }
                        linha("Imprimir", "printer") { aba.imprime() }
                    }
                }
                grupo {
                    if !abas.fechadas.isEmpty { linha("Reabrir aba fechada", "arrow.uturn.backward.square") { abas.reabre() } }
                    if aba.url != nil { Button { folha = .site } label: { rotulo("Ajustes deste site", "slider.horizontal.3") } }
                    Button { folha = .qr } label: { rotulo("Ler QR code", "qrcode.viewfinder") }
                }
            }
            .buttonStyle(BotaoVivo())
            .padding(16)
            .padding(.top, 12)
        }
        .background(Cores.fundo)
    }

    /// Fecha o painel antes, para o que abrir depois não brigar com ele.
    private func faz(_ acao: @escaping @MainActor () -> Void) {
        folha = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            acao()
        }
    }

    private func bloco(_ nome: String, _ icone: String, _ acao: @escaping @MainActor () -> Void) -> some View {
        Button { faz(acao) } label: { quadrado(nome, icone) }
    }

    private func outra(_ nome: String, _ icone: String, _ qual: TelaNavegador.Folha) -> some View {
        Button { folha = qual } label: { quadrado(nome, icone) }
    }

    private func quadrado(_ nome: String, _ icone: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icone).font(.system(size: 21, weight: .medium)).foregroundStyle(Cores.destaque(aba.privada)).frame(height: 24)
            Text(nome).font(.caption.weight(.medium)).foregroundStyle(Cores.texto).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 78)
        .background(Cores.cartao, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func linha(_ nome: String, _ icone: String, _ acao: @escaping @MainActor () -> Void) -> some View {
        Button { faz(acao) } label: { rotulo(nome, icone) }
    }

    private func rotulo(_ nome: String, _ icone: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icone).font(.system(size: 17)).foregroundStyle(Cores.destaque(aba.privada)).frame(width: 26)
            Text(nome).foregroundStyle(Cores.texto)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 46)
        .contentShape(Rectangle())
    }

    private func grupo<V: View>(@ViewBuilder _ v: () -> V) -> some View {
        VStack(spacing: 0, content: v).padding(.vertical, 4)
            .background(Cores.cartao, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
