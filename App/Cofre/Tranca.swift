import LocalAuthentication
import SwiftUI

/// Travas com Face ID ou a senha do iPhone.
@MainActor
@Observable
final class Tranca {
    static let shared = Tranca()
    private(set) var appAberto = false
    private(set) var privadasAbertas = false
    private(set) var perguntando = false

    var travaApp: Bool { Preferencias.shared.atual.travaApp && !appAberto }
    var travaPrivadas: Bool { Preferencias.shared.atual.travaPrivadas && !privadasAbertas }

    func fechaTudo() {
        appAberto = false
        privadasAbertas = false
        // O que saiu do cofre não fica aberto esperando
        if Tocador.shared.tocaDoCofre { Tocador.shared.fecha() }
        Cofre.shared.vendo = nil
        Cofre.shared.fecha()
    }

    /// Acabou de provar quem é: ligar a trava não tranca na mesma hora.
    func jaAbriu() {
        appAberto = true
        privadasAbertas = true
    }

    func abreApp() async { if await pergunta("Abrir o Garimpo") { appAberto = true } }
    func abrePrivadas() async { if await pergunta("Ver as abas privadas") { privadasAbertas = true } }

    /// Face ID e, se falhar, a senha do iPhone.
    func pergunta(_ motivo: String) async -> Bool { await autentica(motivo) != nil }

    /// O contexto aprovado também abre a chave do cofre no Chaveiro, sem perguntar de novo.
    func autentica(_ motivo: String) async -> LAContext? {
        guard !perguntando else { return nil }
        perguntando = true
        defer { perguntando = false }
        let c = LAContext()
        c.localizedCancelTitle = "Cancelar"
        return ((try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: motivo)) ?? false) ? c : nil
    }

    /// Sem senha no iPhone não existe trava de verdade.
    static var disponivel: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }
}

struct TelaTrancada: View {
    let titulo: String
    let abre: () async -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill").font(.system(size: 46)).foregroundStyle(Cores.ouro)
            Text(titulo).font(.title3.bold()).foregroundStyle(Cores.texto)
            Button("Desbloquear") { Task { await abre() } }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Cores.fundo)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Cores.fundo.ignoresSafeArea())
        .task { if UIApplication.shared.applicationState != .background { await abre() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                await abre()
            }
        }
    }
}
