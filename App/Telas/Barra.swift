import Nucleo
import SwiftUI

/// Barra de baixo: endereço em cima, botões embaixo. O botão de mídia fica no centro, ao alcance do polegar.
struct Barra: View {
    @Environment(Abas.self) private var abas
    let aba: Aba
    @Binding var folha: TelaNavegador.Folha?

    private var cor: Color { Cores.destaque(aba.privada) }

    var body: some View {
        VStack(spacing: 4) {
            endereco
            HStack(spacing: 0) {
                botao("chevron.left", "Voltar", ativo: aba.podeVoltar) { aba.volta() }
                botao("chevron.right", "Avançar", ativo: aba.podeAvancar) { aba.avanca() }
                midias
                downloads
                abasAbertas
                menu
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .background(alignment: .top) {
            Cores.fundo.ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) { progresso }
    }

    private var endereco: some View {
        HStack(spacing: 4) {
            Button { withAnimation(.garimpo) { abas.buscando = true } } label: {
                HStack(spacing: 7) {
                    if aba.privada { Image(systemName: "eye.slash.fill").foregroundStyle(cor) }
                    if aba.url?.scheme == "http" {
                        Image(systemName: "lock.open.fill").foregroundStyle(Cores.alerta)
                            .accessibilityLabel("Site sem conexão segura")
                    }
                    Text(aba.url == nil ? "Buscar ou digitar endereço" : Endereco.siteCurto(aba.url))
                        .foregroundStyle(aba.url == nil ? Cores.apagado : Cores.texto)
                        .lineLimit(1)
                }
                .font(.body)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if aba.temLeitura {
                Button { Task { await aba.abreLeitura() } } label: {
                    Image(systemName: "doc.plaintext").font(.system(size: 15, weight: .semibold)).foregroundStyle(cor)
                        .frame(width: 36, height: 46).contentShape(Rectangle())
                }
                .buttonStyle(BotaoVivo())
                .accessibilityLabel("Modo leitura")
            }
            if aba.url != nil {
                Button { aba.carregando ? aba.para() : aba.recarrega() } label: {
                    Image(systemName: aba.carregando ? "xmark" : "arrow.clockwise")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Cores.apagado)
                        .frame(width: 44, height: 46)
                        .contentShape(Rectangle())
                }
                .buttonStyle(BotaoVivo())
                .accessibilityLabel(aba.carregando ? "Parar" : "Recarregar")
            }
        }
        .padding(.leading, aba.url == nil ? 0 : 44) // mantém o nome do site no meio
        .background(Cores.campo, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        // Deslizar de lado troca de aba; para cima abre a grade
        .highPriorityGesture(DragGesture(minimumDistance: 24).onEnded { g in
            let (x, y) = (g.translation.width, g.translation.height)
            if abs(x) > abs(y), abs(x) > 50 { withAnimation(.garimpo) { abas.vizinha(x < 0 ? 1 : -1) } } else if y < -30 { abas.abreGrade() }
        })
    }

    private var progresso: some View {
        GeometryReader { g in
            Rectangle()
                .fill(cor)
                .frame(width: g.size.width * (aba.carregando ? max(aba.progresso, 0.05) : 1), height: 2)
                .opacity(aba.carregando ? 1 : 0)
                .animation(.easeOut(duration: 0.25), value: aba.progresso)
                .animation(.easeOut(duration: 0.3), value: aba.carregando)
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }

    private var midias: some View {
        let quantas = aba.achados.midias.count
        let achou = !aba.achados.vazio
        return Button { folha = .midias } label: {
            HStack(spacing: 5) {
                Image(systemName: "play.square.stack.fill").font(.system(size: 19))
                if quantas > 0 {
                    Text("\(quantas)")
                        .font(.subheadline.bold().monospacedDigit())
                        .contentTransition(.numericText())
                }
            }
            .foregroundStyle(achou ? Cores.fundo : Cores.apagado)
            .padding(.horizontal, 14)
            .frame(minWidth: 52, minHeight: 36)
            .background(achou ? cor : Cores.campo, in: Capsule())
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
            .animation(.garimpo, value: quantas)
        }
        .buttonStyle(BotaoVivo())
        .sensoryFeedback(.impact(weight: .light), trigger: achou) { antes, agora in !antes && agora }
        .accessibilityLabel(quantas == 0 ? "Mídias da página" : "Mídias da página: \(quantas)")
    }

    private var downloads: some View {
        let ativos = Baixador.shared.ativos
        return Button { folha = .downloads } label: {
            ZStack {
                if ativos > 0 {
                    Circle().stroke(Cores.campo, lineWidth: 3)
                    Circle().trim(from: 0, to: max(Baixador.shared.parteGeral, 0.03))
                        .stroke(cor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "arrow.down").font(.system(size: 13, weight: .bold))
                } else {
                    Image(systemName: "arrow.down.circle").font(.system(size: 21))
                }
            }
            .foregroundStyle(ativos > 0 ? cor : Cores.texto)
            .frame(width: 28, height: 28)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(BotaoVivo())
        .accessibilityLabel(ativos > 0 ? "Downloads: \(ativos) em andamento" : "Downloads")
    }

    private var abasAbertas: some View {
        let quantas = abas.de(privada: aba.privada).count
        return Button { abas.abreGrade() } label: {
            Text(quantas > 99 ? "99+" : "\(quantas)")
                .font(.system(size: quantas > 99 ? 9 : 13, weight: .bold, design: .rounded))
                .frame(width: 24, height: 24)
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(lineWidth: 2))
                .foregroundStyle(aba.privada ? cor : Cores.texto)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(BotaoVivo())
        .accessibilityLabel("Abas abertas: \(quantas)")
    }

    private var menu: some View {
        Menu {
            Button("Nova aba", systemImage: "plus.square") { abas.nova(privada: false) }
            Button("Nova aba privada", systemImage: "eye.slash") { abas.nova(privada: true) }
            if let url = aba.url {
                Section {
                    Button(Caderno.shared.ehFavorito(url) ? "Tirar dos favoritos" : "Favoritar", systemImage: Caderno.shared.ehFavorito(url) ? "star.slash" : "star") {
                        Caderno.shared.alterna(url, nome: aba.nome)
                    }
                    ShareLink(item: url) { Label("Compartilhar", systemImage: "square.and.arrow.up") }
                    Button("Copiar link", systemImage: "doc.on.doc") {
                        UIPasteboard.general.url = url
                        aba.aviso = "Link copiado"
                    }
                }
                Section {
                    Button("Modo leitura", systemImage: "doc.plaintext") { Task { await aba.abreLeitura() } }
                    Button(aba.traduzida ? "Ver original" : "Traduzir página", systemImage: "character.bubble") { aba.traduz() }
                    Button("Encontrar na página", systemImage: "magnifyingglass") { aba.procura() }
                    Menu("Mais da página", systemImage: "wrench.and.screwdriver") {
                        Button(aba.computador ? "Versão de celular" : "Versão de computador", systemImage: "desktopcomputer") { aba.alternaComputador() }
                        Button("Salvar em PDF", systemImage: "doc.richtext") { Task { await aba.salvaPDF() } }
                        Button("Imprimir", systemImage: "printer") { aba.imprime() }
                        Button("Página inicial", systemImage: "house") { aba.vaiParaInicio() }
                    }
                    Button("Ajustes deste site", systemImage: "slider.horizontal.3") { folha = .site }
                }
            }
            Section {
                Button("Favoritos e histórico", systemImage: "clock.arrow.circlepath") { folha = .caderno }
                Button("Ler QR code", systemImage: "qrcode.viewfinder") { folha = .qr }
                Button("Ajustes", systemImage: "gearshape") { folha = .ajustes }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 21))
                .foregroundStyle(Cores.texto)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Mais opções")
    }

    private func botao(_ icone: String, _ nome: String, ativo: Bool, _ faz: @escaping () -> Void) -> some View {
        Button(action: faz) {
            Image(systemName: icone)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(ativo ? Cores.texto : Cores.apagado.opacity(0.45))
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(BotaoVivo())
        .disabled(!ativo)
        .accessibilityLabel(nome)
    }
}
