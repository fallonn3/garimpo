import SwiftUI

/// O iPhone acorda o app por aqui quando um download termina em segundo plano.
final class Porteiro: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = Baixador.shared
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        let antes = Baixador.shared.avisaSistema
        Baixador.shared.avisaSistema = { antes?(); completionHandler() }
    }
}

@main
struct GarimpoApp: App {
    @UIApplicationDelegateAdaptor(Porteiro.self) private var porteiro
    @State private var abas = Abas.shared

    var body: some Scene {
        WindowGroup {
            Raiz()
                .environment(abas)
                .tint(Cores.ouro)
                .onOpenURL { abas.recebe($0) }
        }
    }
}

/// Junta as telas principais: a página, a grade de abas e a busca ficam uma sobre a outra.
struct Raiz: View {
    @Environment(Abas.self) private var abas
    @Environment(\.scenePhase) private var fase
    @Environment(\.colorScheme) private var tema

    /// Trancado, ou saindo do app com algo que não deve aparecer na lista de apps recentes
    private var cobre: Bool {
        let p = Preferencias.shared.atual
        return Tranca.shared.travaApp || (fase != .active && (abas.temPrivadaNaTela || p.travaApp || Cofre.shared.emUso))
    }

    var body: some View {
        ZStack {
            TelaNavegador()
                .ignoresSafeArea(.keyboard)

            if abas.mostraGrade {
                GradeDeAbas()
                    .transition(.scale(scale: 1.06).combined(with: .opacity))
                    .zIndex(1)
            }
            if abas.buscando {
                TelaDeBusca()
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
                    .zIndex(2)
            }
            if Tranca.shared.travaPrivadas && abas.atual.privada && !abas.mostraGrade {
                VStack(spacing: 0) {
                    TelaTrancada(titulo: "Abas privadas trancadas") { await Tranca.shared.abrePrivadas() }
                    Button("Ver outras abas") { abas.mostraGrade = true }.padding(20)
                }
                .background(Cores.fundo.ignoresSafeArea())
                .zIndex(3)
            }
        }
        .background { VigiaDaJanela() }
        .onChange(of: fase) { _, nova in
            if nova == .background {
                abas.salva()
                Tranca.shared.fechaTudo()
                // Uma folha aberta ficaria por cima da trava das privadas
                if Preferencias.shared.atual.travaPrivadas && abas.atual.privada { abas.atual.toque = nil; abas.atual.escolheQualidade = nil; abas.atual.leitura = nil; abas.recolheu += 1 }
            }
        }
        .onChange(of: cobre, initial: true) { _, c in Cortina.shared.mostra(c) }
        .onChange(of: Preferencias.shared.atual) { _, _ in abas.aplicaEscolhas() }
        .onChange(of: tema) { _, _ in abas.aplicaEscolhas() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            abas.poupaMemoria(manter: 0)
        }
    }
}

/// Avisa quando o app já tem janela, a hora certa de criar as páginas.
private struct VigiaDaJanela: UIViewRepresentable {
    final class Vista: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            // Um instante depois, para não mexer nas telas no meio do desenho
            if window != nil { DispatchQueue.main.async { Abas.shared.chegouJanela() } }
        }
    }

    func makeUIView(context: Context) -> Vista { Vista() }
    func updateUIView(_ v: Vista, context: Context) {}
}

/// Janela própria, acima de folhas e do player: nada escapa da trava.
@MainActor
private final class Cortina {
    static let shared = Cortina()
    private var janela: UIWindow?

    func mostra(_ sim: Bool) {
        if janela == nil, sim, let cena = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let j = UIWindow(windowScene: cena)
            j.windowLevel = .alert + 1
            j.rootViewController = UIHostingController(rootView: Pano().tint(Cores.ouro))
            janela = j
        }
        janela?.isHidden = !sim
    }

    private struct Pano: View {
        var body: some View {
            if Tranca.shared.travaApp {
                TelaTrancada(titulo: "Garimpo trancado") { await Tranca.shared.abreApp() }
            } else {
                ZStack {
                    Cores.fundo.ignoresSafeArea()
                    Image(systemName: "eye.slash.fill").font(.system(size: 44)).foregroundStyle(Cores.privado)
                }
                .accessibilityHidden(true)
            }
        }
    }
}
