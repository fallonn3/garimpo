import Nucleo
import SwiftUI
import WebKit

struct TelaNavegador: View {
    @Environment(Abas.self) private var abas
    @State private var mostraMidias = false
    @State private var mostraAjustes = false
    @State private var mostraDownloads = false

    var body: some View {
        @Bindable var aba = abas.atual
        VStack(spacing: 0) {
            ZStack {
                if aba.url == nil {
                    Inicio()
                } else {
                    FolhaWeb(web: aba.web)
                    if let erro = aba.erro { TelaDeErro(texto: erro) { aba.recarrega() } }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) { Recado(aba: aba) }

            Barra(aba: aba, mostraMidias: $mostraMidias, mostraAjustes: $mostraAjustes, mostraDownloads: $mostraDownloads)
        }
        .background(Cores.fundo.ignoresSafeArea())
        .sheet(isPresented: $mostraMidias) {
            TelaDeMidias(aba: aba)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $mostraAjustes) { Ajustes() }
        .sheet(isPresented: $mostraDownloads) { TelaDeDownloads(aba: aba) }
        .sheet(item: $aba.toque) { t in
            TelaDeToque(aba: aba, toque: t)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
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

private struct TelaDeErro: View {
    let texto: String
    let tenta: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(Cores.ouro)
            Text("A página não abriu").font(.title3.bold())
            Text(texto)
                .font(.subheadline)
                .foregroundStyle(Cores.apagado)
                .multilineTextAlignment(.center)
            Button("Tentar de novo", action: tenta)
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Cores.fundo)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Cores.texto)
        .background(Cores.fundo)
    }
}

/// Aviso curto acima da barra, que some sozinho.
private struct Recado: View {
    let aba: Aba

    var body: some View {
        ZStack {
            if let aviso = aba.aviso {
                Text(aviso)
                    .font(.footnote.weight(.medium))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Cores.texto)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: aviso) {
                        try? await Task.sleep(for: .seconds(3.5))
                        if !Task.isCancelled { aba.aviso = nil }
                    }
            }
        }
        .animation(.garimpo, value: aba.aviso)
    }
}
