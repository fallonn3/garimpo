import NaturalLanguage
import SwiftUI
import Translation

/// Traduz a página no próprio iPhone, sem mandar o texto para ninguém (iOS 18 em diante).
struct TradutorDaPagina: ViewModifier {
    let aba: Aba

    func body(content: Content) -> some View {
        if #available(iOS 18, *) { content.modifier(Tradutor18(aba: aba)) } else { content }
    }
}

@available(iOS 18, *)
private struct Tradutor18: ViewModifier {
    let aba: Aba
    @State private var ajuste: TranslationSession.Configuration?
    @State private var alvo: Aba?
    @State private var textos: [String] = []

    func body(content: Content) -> some View {
        content
            .onChange(of: aba.querTraduzir, initial: true) { _, quer in
                if quer { aba.querTraduzir = false; Task { await comeca() } }
            }
            .translationTask(ajuste) { sessao in await traduz(sessao) }
    }

    private func comeca() async {
        let a = aba
        textos = (try? await a.chama("return garimpo.textos()")) as? [String] ?? []
        guard !textos.isEmpty else { a.aviso = "Não achei texto para traduzir."; return }
        let quem = NLLanguageRecognizer()
        quem.processString(textos.joined(separator: " ").prefix(4000).description)
        guard let lingua = quem.dominantLanguage, lingua != .portuguese else { a.aviso = "Esta página já parece estar em português."; return }
        alvo = a
        let nova = TranslationSession.Configuration(source: Locale.Language(identifier: lingua.rawValue), target: Locale.Language(identifier: "pt-BR"))
        // Mesma língua da última vez: só trocar pelo igual não dispararia de novo
        if ajuste?.source == nova.source { ajuste?.invalidate() } else { ajuste = nova }
    }

    private func traduz(_ sessao: TranslationSession) async {
        guard let alvo, !textos.isEmpty else { return }
        let endereco = alvo.url
        do {
            for comeco in stride(from: 0, to: textos.count, by: 60) {
                let lote = (comeco..<min(comeco + 60, textos.count)).map { TranslationSession.Request(sourceText: textos[$0], clientIdentifier: "\($0)") }
                let prontos = try await sessao.translations(from: lote)
                // Saiu da página no meio: não escreve na outra
                guard alvo.url == endereco else { return }
                var partes: [[Any]] = []
                for r in prontos {
                    if let n = r.clientIdentifier.flatMap({ Int($0) }) { partes.append([n, r.targetText]) }
                }
                try await alvo.chama("garimpo.traduz(partes)", ["partes": partes])
                alvo.traduzida = true
            }
            alvo.aviso = "Página traduzida"
        } catch {
            alvo.aviso = "Não deu para traduzir. O iPhone pode precisar baixar o idioma."
        }
    }
}
