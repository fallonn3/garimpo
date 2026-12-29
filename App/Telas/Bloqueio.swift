import Nucleo
import SwiftUI

/// O que está marcado na página para sumir.
struct Alvo: Equatable {
    var nivel: Int, total: Int, parecidos: Int, iguais: Bool, largura: Int, altura: Int
    /// Cobre a tela quase toda: pode ser o próprio site
    var tudo: Bool

    init?(_ v: Any?) {
        guard let m = v as? [String: Any], let n = m["nivel"] as? Int, let t = m["total"] as? Int, t > 0, n >= 0, n < t else { return nil }
        (nivel, total) = (n, t)
        parecidos = m["parecidos"] as? Int ?? 1
        iguais = m["iguais"] as? Bool ?? false
        largura = m["largura"] as? Int ?? 0
        altura = m["altura"] as? Int ?? 0
        tudo = m["tudo"] as? Bool ?? false
    }
}

extension Aba {
    func alternaBloqueio() {
        bloqueando.toggle()
        alvo = nil
        recolhida = false
        if bloqueando, mira { alternaMira() }
        Task { _ = try? await chama("return garimpo.apagar(liga)", ["liga": bloqueando]) }
    }

    func ajustaAlvo(_ nivel: Int, iguais: Bool) {
        Task { alvo = Alvo(try? await chama("return garimpo.ajusta(n, todos)", ["n": nivel, "todos": iguais])) }
    }

    func bloqueiaAlvo() {
        Task {
            guard let r = (try? await chama("return garimpo.regraDoAlvo()")) as? String, !r.isEmpty, r.count <= 600 else {
                aviso = "Não deu para bloquear este item."
                return
            }
            alvo = nil
            if privada {
                // Aba privada não deixa rastro: vale só até sair da página
                bloqueadosAgora.append(r)
                await mandaRegras()
            } else {
                var l = Preferencias.shared.atual.bloqueados[site] ?? []
                if !l.contains(r) { l.append(r) }
                Preferencias.shared.atual.bloqueados[site] = Array(l.suffix(200))
            }
        }
    }

    var bloqueadosAqui: [String] { (Preferencias.shared.atual.bloqueados[site] ?? []) + bloqueadosAgora }

    func desfazBloqueio() {
        if !bloqueadosAgora.isEmpty {
            bloqueadosAgora.removeLast()
            Task { await mandaRegras() }
        } else if var l = Preferencias.shared.atual.bloqueados[site], !l.isEmpty {
            l.removeLast()
            Preferencias.shared.atual.bloqueados[site] = l.isEmpty ? nil : l
        }
    }

    func mandaRegras() async { _ = try? await chama("garimpo.regras(l)", ["l": bloqueadosAqui]) }
}

/// Painel embaixo da página enquanto a pessoa escolhe o que vai sumir.
struct PainelDeBloqueio: View {
    let aba: Aba

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(aba.alvo == nil ? "Toque no que quer bloquear" : "Área marcada").font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                if !aba.bloqueadosAqui.isEmpty {
                    Button("Desfazer") { aba.desfazBloqueio() }.frame(minWidth: 44, minHeight: 44)
                }
                Button("Sair") { aba.alternaBloqueio() }.bold().frame(minWidth: 44, minHeight: 44).accessibilityLabel("Sair do bloqueio")
            }
            if let a = aba.alvo {
                HStack(spacing: 10) {
                    passo("Menor", "minus", a.nivel > 0) { aba.ajustaAlvo(a.nivel - 1, iguais: a.iguais) }
                    VStack(spacing: 2) {
                        Text("\(a.nivel + 1) de \(a.total)").font(.subheadline.bold().monospacedDigit())
                        Text("\(a.largura) × \(a.altura)").font(.caption.monospacedDigit()).foregroundStyle(Cores.apagado)
                    }
                    .frame(maxWidth: .infinity)
                    passo("Maior", "plus", a.nivel < a.total - 1) { aba.ajustaAlvo(a.nivel + 1, iguais: a.iguais) }
                }
                if a.parecidos > 1 {
                    Picker("Quais", selection: Binding(get: { a.iguais }, set: { aba.ajustaAlvo(a.nivel, iguais: $0) })) {
                        Text("Só este").tag(false)
                        Text("Todos parecidos (\(a.parecidos))").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if a.tudo {
                    Label("Isto cobre quase a tela toda. Se o site sumir, toque em Desfazer.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(Cores.alerta).frame(maxWidth: .infinity, alignment: .leading)
                }
                Button { aba.bloqueiaAlvo() } label: {
                    Text("Bloquear").bold().foregroundStyle(Cores.fundo).frame(maxWidth: .infinity, minHeight: 46).background(Cores.ouro, in: Capsule())
                }
                .buttonStyle(BotaoVivo())
            }
        }
        .foregroundStyle(Cores.texto)
        .tint(Cores.ouro)
        .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12).padding(.bottom, 8)
        .sensoryFeedback(.selection, trigger: aba.alvo)
        .animation(.garimpo, value: aba.alvo == nil)
    }

    private func passo(_ nome: String, _ icone: String, _ pode: Bool, _ faz: @escaping () -> Void) -> some View {
        Button(action: faz) {
            Label(nome, systemImage: icone).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 44).background(Cores.campo, in: Capsule())
        }
        .buttonStyle(BotaoVivo())
        .disabled(!pode)
        .opacity(pode ? 1 : 0.4)
    }
}
