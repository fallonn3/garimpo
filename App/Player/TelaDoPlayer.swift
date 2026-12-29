import AVFoundation
import AVKit
import Nucleo
import SwiftUI
import UniformTypeIdentifiers

struct TelaDoPlayer: View {
    private var t: Tocador { .shared }
    @State private var controles = true
    @State private var arrastando: Double?
    @State private var toque = 0
    @State private var escolheLegenda = false
    @State private var mostraFila = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if t.faixa?.soAudio ?? false {
                Image(systemName: "waveform")
                    .font(.system(size: 110, weight: .light))
                    .foregroundStyle(Cores.ouro)
                    .symbolEffect(.variableColor.iterative, isActive: t.tocando)
            } else {
                Palco().ignoresSafeArea()
            }

            // Toque simples mostra os controles; dois toques nos lados pulam 10 segundos
            HStack(spacing: 0) {
                lado(-10)
                lado(10)
            }
            .ignoresSafeArea()

            VStack {
                Spacer()
                if !t.legendaAgora.isEmpty {
                    Text(t.legendaAgora)
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(.bottom, controles ? 150 : 40)
                        .padding(.horizontal, 20)
                }
            }
            .allowsHitTesting(false)

            if controles { painel.transition(.opacity) }
            if let e = t.erro {
                ContentUnavailableView("Não deu para tocar", systemImage: "exclamationmark.triangle", description: Text(e))
                    .foregroundStyle(.white)
                    .allowsHitTesting(false)
            }
        }
        .environment(\.colorScheme, .dark)
        .statusBarHidden(!controles)
        .persistentSystemOverlays(controles ? .automatic : .hidden)
        .task(id: toque) {
            // Some sozinho depois de um tempo, se estiver tocando
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled, t.tocando, arrastando == nil, !(t.faixa?.soAudio ?? false) { withAnimation { controles = false } }
        }
        .fileImporter(isPresented: $escolheLegenda, allowedContentTypes: [.plainText, .data]) { r in
            guard let u = try? r.get() else { return }
            let entrou = u.startAccessingSecurityScopedResource()
            defer { if entrou { u.stopAccessingSecurityScopedResource() } }
            if let d = try? Data(contentsOf: u) { t.legendas = Legendas.le(d) }
        }
        .sheet(isPresented: $mostraFila) { filaDeFaixas.presentationDetents([.medium, .large]) }
    }

    private func lado(_ s: Double) -> some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture(count: 2) { t.pula(s); toque += 1 }
            .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { controles.toggle() }; toque += 1 }
            .accessibilityHidden(true)
    }

    private var painel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                icone("chevron.down", "Minimizar") { t.esconde() }
                Text(t.faixa?.titulo ?? "").font(.subheadline.weight(.semibold)).lineLimit(1).frame(maxWidth: .infinity)
                icone("xmark", "Fechar o player") { t.fecha() }
            }
            Spacer()
            HStack(spacing: 26) {
                icone("backward.end.fill", "Anterior") { t.anterior() }
                icone("gobackward.10", "Voltar 10 segundos", 28) { t.pula(-10) }
                icone(t.tocando ? "pause.fill" : "play.fill", t.tocando ? "Pausar vídeo" : "Tocar", 46) { t.alterna() }
                icone("goforward.10", "Avançar 10 segundos", 28) { t.pula(10) }
                icone("forward.end.fill", "Próxima") { t.proxima() }.disabled(!t.temProxima).opacity(t.temProxima ? 1 : 0.35)
            }
            Spacer()
            VStack(spacing: 6) {
                if t.aoVivo {
                    HStack {
                        Button { t.voltaAoVivo(); toque += 1 } label: {
                            HStack(spacing: 6) {
                                Circle().fill(.white).frame(width: 7, height: 7)
                                Text("AO VIVO").font(.caption.weight(.heavy))
                            }
                            .padding(.horizontal, 12).frame(minHeight: 32)
                            .background(Color(red: 0.78, green: 0.1, blue: 0.12), in: Capsule())
                        }
                        .buttonStyle(BotaoVivo())
                        .accessibilityLabel("Voltar ao vivo")
                        Spacer()
                    }
                } else {
                    Slider(value: Binding(get: { arrastando ?? t.tempo }, set: { arrastando = $0 }), in: 0...max(t.duracao, 1)) { mexendo in
                        if !mexendo, let a = arrastando { t.vai(a); arrastando = nil }
                        toque += 1
                    }
                    .tint(Cores.ouro)
                    .accessibilityLabel("Posição")
                    HStack {
                        Text(Midia.tempo(arrastando ?? t.tempo))
                        Spacer()
                        Text(t.duracao > 0 ? Midia.tempo(t.duracao) : "--:--")
                    }
                    .font(.caption.monospacedDigit())
                }
                HStack {
                    Menu {
                        Picker("Velocidade", selection: Binding(get: { t.velocidade }, set: { t.velocidade = $0 })) {
                            ForEach([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3] as [Float], id: \.self) { Text($0.formatted() + "×").tag($0) }
                        }
                    } label: { Text(t.velocidade.formatted() + "×").font(.subheadline.bold()).frame(width: 52, height: 44) }
                    .accessibilityLabel("Velocidade")
                    Spacer()
                    menuDeLegendas
                    Spacer()
                    icone(t.repetir == .uma ? "repeat.1" : "repeat", "Repetir: \(["não", "uma", "todas"][Tocador.Repetir.allCases.firstIndex(of: t.repetir)!])") {
                        let c = Tocador.Repetir.allCases
                        t.repetir = c[(c.firstIndex(of: t.repetir)! + 1) % c.count]
                    }
                    .foregroundStyle(t.repetir == .nao ? .white : Cores.ouro)
                    Spacer()
                    if t.fila.count > 1 { icone("list.bullet", "Fila") { mostraFila = true }; Spacer() }
                    if t.podePiP { icone("pip.enter", "Janela flutuante") { t.alternaPiP() }; Spacer() }
                    icone("rotate.right", "Girar a tela", action: gira)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background {
            LinearGradient(colors: [.black.opacity(0.7), .clear, .clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)
        }
    }

    private var menuDeLegendas: some View {
        Menu {
            Button("Abrir arquivo .srt ou .vtt", systemImage: "folder") { escolheLegenda = true }
            if !t.legendas.isEmpty { Button("Tirar o arquivo de legenda", systemImage: "xmark") { t.legendas = [] } }
            if !t.embutidas.isEmpty {
                Picker("No vídeo", selection: Binding(get: { t.embutida }, set: { t.embutida = $0 })) {
                    Text("Desligada").tag(AVMediaSelectionOption?.none)
                    ForEach(t.embutidas, id: \.self) { Text($0.displayName).tag(AVMediaSelectionOption?.some($0)) }
                }
            }
        } label: { Image(systemName: "captions.bubble").font(.system(size: 20)).frame(width: 44, height: 44) }
        .accessibilityLabel("Legendas")
    }

    private var filaDeFaixas: some View {
        NavigationStack {
            List(t.fila) { f in
                Button { t.escolhe(f) } label: {
                    Label(f.titulo, systemImage: f == t.faixa ? "speaker.wave.2.fill" : f.soAudio ? "waveform" : "play")
                        .foregroundStyle(f == t.faixa ? Cores.ouro : Cores.texto)
                }
            }
            .navigationTitle("Fila")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Embaralhar", systemImage: "shuffle") { t.embaralha() } }
        }
    }

    private func icone(_ nome: String, _ rotulo: String, _ tamanho: CGFloat = 20, action: @escaping () -> Void) -> some View {
        Button { action(); toque += 1 } label: {
            Image(systemName: nome).font(.system(size: tamanho, weight: .semibold)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(BotaoVivo())
        .accessibilityLabel(rotulo)
    }

    private func gira() {
        guard let cena = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        cena.requestGeometryUpdate(.iOS(interfaceOrientations: cena.interfaceOrientation.isPortrait ? .landscapeRight : .portrait))
    }
}

/// Onde a imagem do vídeo aparece. A camada é sempre a mesma, para o PiP não cortar.
private struct Palco: UIViewRepresentable {
    final class Vista: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            layer.sublayers?.forEach { $0.frame = bounds }
        }
    }

    func makeUIView(context: Context) -> Vista {
        let v = Vista()
        v.isUserInteractionEnabled = false
        v.layer.addSublayer(Tocador.shared.camada)
        return v
    }

    func updateUIView(_ v: Vista, context: Context) {}
}

/// Fica acima da barra quando algo toca com o player escondido.
struct MiniPlayer: View {
    private var t: Tocador { .shared }

    var body: some View {
        if let f = t.faixa, !t.naTela {
            HStack(spacing: 10) {
                Button { t.mostra() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: f.soAudio ? "waveform" : "play.rectangle.fill").foregroundStyle(Cores.ouro)
                        Text(f.titulo).font(.footnote.weight(.semibold)).foregroundStyle(Cores.texto).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Abrir o player: \(f.titulo)")
                Button { t.alterna() } label: { Image(systemName: t.tocando ? "pause.fill" : "play.fill").frame(width: 44, height: 44) }
                    .accessibilityLabel(t.tocando ? "Pausar vídeo" : "Tocar")
                Button { t.fecha() } label: { Image(systemName: "xmark").frame(width: 36, height: 44) }.accessibilityLabel("Fechar o player")
            }
            .foregroundStyle(Cores.texto)
            .padding(.leading, 14).padding(.trailing, 4)
            .background(Cores.cartao, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 12).padding(.top, 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
