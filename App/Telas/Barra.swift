import Nucleo
import SwiftUI

/// Endereço e, colado nele, o vídeo que a página está tocando. Fica em cima ou embaixo, como a pessoa escolher.
struct Topo: View {
    @Environment(Abas.self) private var abas
    let aba: Aba

    private var cor: Color { Cores.destaque(aba.privada) }
    private var embaixo: Bool { Preferencias.shared.atual.enderecoEmbaixo }

    var body: some View {
        if aba.recolhida { fina } else { inteira }
    }

    /// Lendo a página, as barras encolhem e sobra tela. Um toque traz tudo de volta.
    private var fina: some View {
        Button { withAnimation(.garimpo) { aba.recolhida = false } } label: {
            HStack(spacing: 8) {
                Text(Endereco.siteCurto(aba.url)).font(.caption.weight(.semibold)).foregroundStyle(Cores.texto).lineLimit(1)
                let n = aba.achados.principais.count
                if n > 0 { Label("\(n)", systemImage: "play.square.stack.fill").font(.caption.bold()).foregroundStyle(cor) }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 26)
            .vidro(Capsule())
            .frame(maxWidth: .infinity, minHeight: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mostrar a barra")
    }

    private var inteira: some View {
        VStack(spacing: 0) {
            if embaixo { FaixaDoVideo(aba: aba) }
            endereco
            if !embaixo { FaixaDoVideo(aba: aba) }
        }
        .overlay(alignment: .bottom) { progresso }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .vidro(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.top, embaixo ? 8 : 2).padding(.bottom, embaixo ? 0 : 8)
        .animation(.garimpo, value: aba.faixaFechada)
        .animation(.garimpo, value: aba.achados)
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
        // Deslizar de lado troca de aba; para o meio da tela abre a grade
        .highPriorityGesture(DragGesture(minimumDistance: 24).onEnded { g in
            let (x, y) = (g.translation.width, g.translation.height)
            if abs(x) > abs(y), abs(x) > 50 { withAnimation(.garimpo) { abas.vizinha(x < 0 ? 1 : -1) } } else if embaixo ? y < -30 : y > 30 { abas.abreGrade() }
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
}

/// Embaixo: os botões numa pílula, ao alcance do polegar.
struct Barra: View {
    @Environment(Abas.self) private var abas
    let aba: Aba
    @Binding var folha: TelaNavegador.Folha?
    /// Segurar o botão de mídias liga a mira; soltar não pode abrir a lista
    @State private var segurou = false

    private var cor: Color { Cores.destaque(aba.privada) }

    var body: some View {
        if !aba.recolhida {
            HStack(spacing: 0) {
                botao("chevron.left", "Voltar", ativo: aba.podeVoltar) { aba.volta() }
                botao("house", "Início", ativo: aba.url != nil) { aba.vaiParaInicio() }
                midias
                downloads
                abasAbertas
                menu
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .vidro(Capsule())
            .padding(.horizontal, 12).padding(.top, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var midias: some View {
        let quantas = aba.achados.principais.count
        let achou = !aba.achados.vazio
        return Button { if segurou { segurou = false } else { folha = .midias } } label: {
            HStack(spacing: 5) {
                Image(systemName: "play.square.stack.fill").font(.system(size: 19))
                if quantas > 0 {
                    Text("\(quantas)")
                        .font(.subheadline.bold().monospacedDigit())
                        .fixedSize()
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
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            guard aba.url != nil else { return }
            segurou = true
            aba.alternaMira()
            // Se o iPhone já tiver descartado o toque, não deixa o próximo sem efeito
            Task { try? await Task.sleep(for: .seconds(1.2)); segurou = false }
        })
        .sensoryFeedback(.impact, trigger: aba.mira)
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
        Button { folha = .menu } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 21))
                .foregroundStyle(Cores.texto)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(BotaoVivo())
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
