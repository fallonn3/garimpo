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
    @State private var abas = Abas()

    var body: some Scene {
        WindowGroup {
            Raiz()
                .environment(abas)
                .tint(Cores.ouro)
        }
    }
}

/// Junta as telas principais: a página, a grade de abas e a busca ficam uma sobre a outra.
struct Raiz: View {
    @Environment(Abas.self) private var abas
    @Environment(\.scenePhase) private var fase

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
                    .transition(.opacity)
                    .zIndex(2)
            }
            // Esconde a aba privada na lista de apps recentes
            if fase != .active && abas.temPrivadaNaTela {
                CapaPrivada().zIndex(3)
            }
        }
        .onChange(of: fase) { _, nova in
            if nova == .background { abas.salva() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            abas.poupaMemoria(manter: 0)
        }
    }
}

private struct CapaPrivada: View {
    var body: some View {
        ZStack {
            Cores.fundo.ignoresSafeArea()
            Image(systemName: "eye.slash.fill")
                .font(.system(size: 44))
                .foregroundStyle(Cores.privado)
        }
        .accessibilityHidden(true)
    }
}
