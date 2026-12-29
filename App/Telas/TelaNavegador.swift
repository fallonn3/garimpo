import Nucleo
import SwiftUI
import WebKit

struct TelaNavegador: View {
    /// Folhas que abrem por cima da página. Uma de cada vez.
    enum Folha: String, Identifiable {
        case menu, midias, ajustes, downloads, caderno, site, qr
        var id: String { rawValue }
    }

    @Environment(Abas.self) private var abas
    @State private var folha: Folha?
    @Environment(\.colorScheme) private var tema

    private var embaixo: Bool { Preferencias.shared.atual.enderecoEmbaixo }

    /// Em volta da página vai a cor do site, se o relógio do iPhone continuar legível em cima dela.
    private func fundo(_ aba: Aba) -> Color {
        guard aba.url != nil, let c = aba.corDoSite, c.escura == (tema == .dark) else { return Cores.fundo }
        return Color(uiColor: c)
    }

    var body: some View {
        @Bindable var aba = abas.atual
        VStack(spacing: 0) {
            if !embaixo { Topo(aba: aba) }
            ZStack {
                if aba.url == nil {
                    Inicio()
                } else {
                    FolhaWeb(web: aba.web)
                    if let u = aba.semHTTPS {
                        SemHTTPS(url: u, aba: aba)
                    } else if let erro = aba.erro {
                        TelaDeErro(texto: erro) { aba.recarrega() }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) { Recado(aba: aba) }
            .overlay(alignment: .top) {
                if aba.mira {
                    HStack(spacing: 10) {
                        Image(systemName: "scope").foregroundStyle(Cores.ouro)
                        Text("Toque no que quer capturar").font(.footnote.weight(.semibold)).foregroundStyle(Cores.texto)
                        Button("Sair") { aba.alternaMira() }.font(.footnote.bold()).foregroundStyle(Cores.ouro).frame(minWidth: 44, minHeight: 40)
                            .accessibilityLabel("Sair da mira")
                    }
                    .padding(.leading, 14).padding(.trailing, 6)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.garimpo, value: aba.mira)

            // No lugar das barras, para não tapar o que a pessoa quer marcar
            if aba.bloqueando {
                PainelDeBloqueio(aba: aba)
            } else {
                if let g = aba.gravacao { FaixaDaGravacao(aba: aba, gravacao: g) }
                MiniPlayer()
                if embaixo { Topo(aba: aba) }
                Barra(aba: aba, folha: $folha)
            }
        }
        .background(fundo(aba).ignoresSafeArea())
        .background { AtalhosDoTeclado(folha: $folha) }
        .animation(.garimpo, value: Tocador.shared.naTela)
        .sheet(item: $folha) { f in
            switch f {
            case .menu: TelaDoMenu(aba: aba, folha: $folha).presentationDetents([.fraction(0.85), .large]).presentationDragIndicator(.visible)
            case .midias: TelaDeMidias(aba: aba).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            case .ajustes: Ajustes()
            case .downloads: Biblioteca(aba: aba)
            case .caderno: TelaDoCaderno(aba: aba)
            case .site: AjustesDoSite(aba: aba).presentationDetents([.medium, .large])
            case .qr: LeitorDeQR { t in
                folha = nil
                if abas.atual.url != nil { abas.nova(privada: abas.atual.privada) }
                abas.vai(t)
            }
            }
        }
        .sheet(item: $aba.toque) { t in
            TelaDeToque(aba: aba, toque: t)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $aba.escolheQualidade) { m in
            NavigationStack { TelaDeQualidade(aba: aba, midia: m) { aba.escolheQualidade = nil } }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $aba.leitura) { TelaDeLeitura(leitura: $0, aba: aba) }
        .modifier(TradutorDaPagina(aba: aba))
        .onChange(of: abas.pedidoDeFora, initial: true) { _, p in atende(p) }
        .onChange(of: abas.recolheu) { _, _ in folha = nil }
    }

    private func atende(_ p: PedidoDeFora?) {
        guard let p else { return }
        abas.pedidoDeFora = nil
        switch p {
        case .downloads: folha = .downloads
        case .qr: folha = .qr
        case .baixar(let u):
            // Pergunta: qualquer app pode mandar um link desses
            Task {
                if await Dialogo.mostra("Baixar arquivo?", u.absoluteString, ok: "Baixar", cancelar: true).ok { abas.atual.baixa(u) }
            }
        }
    }
}

/// Encaixa a página do WebKit no SwiftUI. Troca a página de dentro quando a aba muda.
private struct FolhaWeb: UIViewRepresentable {
    let web: WKWebView?

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ caixa: UIView, context: Context) {
        guard web?.superview !== caixa || web == nil else { return }
        caixa.subviews.forEach { $0.removeFromSuperview() }
        guard let web else { return }
        web.frame = caixa.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        caixa.addSubview(web)
    }
}

/// Teclado externo. Nada depende das teclas F.
private struct AtalhosDoTeclado: View {
    @Environment(Abas.self) private var abas
    @Binding var folha: TelaNavegador.Folha?

    var body: some View {
        Group {
            tecla("Nova aba", "t") { abas.nova(privada: false) }
            tecla("Nova aba privada", "n", [.command, .shift]) { abas.nova(privada: true) }
            tecla("Fechar aba", "w") { abas.fecha(abas.atual) }
            tecla("Endereço", "l") { abas.buscando = true }
            tecla("Recarregar", "r") { abas.atual.recarrega() }
            tecla("Voltar", "[") { abas.atual.volta() }
            tecla("Avançar", "]") { abas.atual.avanca() }
            tecla("Encontrar na página", "f") { abas.atual.procura() }
            tecla("Favoritar", "d") { if let u = abas.atual.url { Caderno.shared.alterna(u, nome: abas.atual.nome) } }
            tecla("Downloads", "j") { folha = .downloads }
        }
        Group {
            tecla("Aba seguinte", "]", [.command, .shift]) { abas.vizinha(1) }
            tecla("Aba anterior", "[", [.command, .shift]) { abas.vizinha(-1) }
            tecla("Reabrir aba fechada", "t", [.command, .shift]) { abas.reabre() }
            tecla("Histórico", "y") { folha = .caderno }
            tecla("Imprimir", "p") { abas.atual.imprime() }
            tecla("Ajustes", ",") { folha = .ajustes }
        }
    }

    private func tecla(_ nome: String, _ k: KeyEquivalent, _ m: EventModifiers = .command, _ faz: @escaping () -> Void) -> some View {
        Button("Teclado: " + nome, action: faz).keyboardShortcut(k, modifiers: m).opacity(0).accessibilityHidden(true)
    }
}

private struct SemHTTPS: View {
    let url: URL
    let aba: Aba

    var body: some View {
        Cartaz(icone: "lock.open.trianglebadge.exclamationmark.fill", cor: Cores.alerta, titulo: "Site sem conexão segura",
               texto: "\(Endereco.siteCurto(url)) não usa HTTPS. O que você digitar pode ser visto por outras pessoas na rede. Evite senhas e cartões.") {
            Button("Voltar") { aba.desisteSemHTTPS() }
                .buttonStyle(.borderedProminent).foregroundStyle(Cores.fundo)
            Button("Abrir mesmo assim") {
                if let h = url.host { aba.aceitos.insert(h) }
                aba.abre(url)
            }
            .foregroundStyle(Cores.alerta)
        }
    }
}

private struct TelaDeErro: View {
    let texto: String
    let tenta: () -> Void

    var body: some View {
        Cartaz(icone: "wifi.exclamationmark", cor: Cores.ouro, titulo: "A página não abriu", texto: texto) {
            Button("Tentar de novo", action: tenta).buttonStyle(.borderedProminent).foregroundStyle(Cores.fundo)
        }
    }
}

private struct Cartaz<Botoes: View>: View {
    let icone: String, cor: Color, titulo: String, texto: String
    @ViewBuilder let botoes: Botoes

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icone).font(.system(size: 40)).foregroundStyle(cor)
            Text(titulo).font(.title3.bold())
            Text(texto).font(.subheadline).foregroundStyle(Cores.apagado).multilineTextAlignment(.center)
            botoes
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Cores.texto)
        .background(Cores.fundo)
    }
}

/// Aviso curto acima da barra, que some sozinho. O que foi bloqueado pode ser aberto por aqui.
private struct Recado: View {
    @Environment(Abas.self) private var abas
    let aba: Aba

    var body: some View {
        VStack(spacing: 0) {
            if let s = aba.segurado {
                caixa(HStack(spacing: 12) {
                    Label(s.texto, systemImage: "hand.raised.fill").lineLimit(2)
                    Button("Abrir") { aba.segurado = nil; abas.nova(privada: aba.privada, url: s.url) }.bold().foregroundStyle(Cores.ouro)
                })
                .task(id: s) { await some(6) { aba.segurado = nil } }
            }
            if let aviso = aba.aviso {
                caixa(Text(aviso).multilineTextAlignment(.center)).task(id: aviso) { await some(3.5) { aba.aviso = nil } }
            }
        }
        .animation(.garimpo, value: aba.aviso)
        .animation(.garimpo, value: aba.segurado)
    }

    private func some(_ s: Double, _ faz: () -> Void) async {
        try? await Task.sleep(for: .seconds(s))
        if !Task.isCancelled { faz() }
    }

    private func caixa(_ v: some View) -> some View {
        v.font(.footnote.weight(.medium))
            .foregroundStyle(Cores.texto)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 12).padding(.bottom, 10)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
