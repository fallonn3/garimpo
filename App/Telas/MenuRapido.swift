import Nucleo
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Menu do iPhone que abre onde o dedo está, com o link em cima. Os detalhes continuam na TelaDeToque.
@MainActor
enum MenuRapido {
    /// Falso = não dá para usar aqui (iPhone antigo, mira ou nada a oferecer): abre o painel no lugar.
    static func mostra(_ toque: Toque, _ aba: Aba) -> Bool {
        guard #available(iOS 17.4, *), !toque.mira, let web = aba.web, let caixa = web.superview, web.window != nil,
              let menu = monta(toque, aba) else { return false }
        caixa.subviews.filter { $0 is Ancora }.forEach { $0.removeFromSuperview() }
        let p = aba.dedo.ultimo ?? CGPoint(x: web.bounds.midX, y: web.bounds.midY)
        let b = Ancora(frame: CGRect(x: p.x, y: p.y, width: 1, height: 1))
        b.isAccessibilityElement = false
        b.menu = menu
        b.showsMenuAsPrimaryAction = true
        caixa.addSubview(b)
        // Na próxima volta: o botão precisa já estar na tela
        DispatchQueue.main.async { [weak b] in b?.performPrimaryAction() }
        return true
    }

    private static func monta(_ t: Toque, _ aba: Aba) -> UIMenu? {
        let midias = aba.midias(de: t)
        // Vídeo sem link ou em formato que não toca: o painel explica o motivo
        if t.temVideo && (midias.isEmpty || midias[0].tipo == .dash) { return nil }
        var grupos: [UIMenuElement] = []
        func grupo(_ itens: [UIMenuElement]) { grupos.append(UIMenu(options: .displayInline, children: itens)) }

        if let m = midias.first {
            var i = [acao("Tocar no player", "play.fill") { aba.tocaDepois(m) }]
            if m.aoVivo {
                i.append(acao("Gravar ao vivo", "record.circle") { aba.grava(m) })
            } else if m.tipo == .hls {
                i.append(acao("Baixar", "arrow.down.to.line") { depois { aba.escolheQualidade = m } })
            } else {
                i.append(acao("Baixar", "arrow.down.to.line") { aba.baixa(m) })
            }
            i.append(acao("Copiar link real", "doc.on.doc") { aba.copiaLink(m) })
            i.append(acao("Abrir em outra aba", "plus.square.on.square") { aba.abreEmOutraAba(m) })
            i.append(acao("Compartilhar link", "square.and.arrow.up") { compartilha(m.url) })
            grupo(i)
        }
        if let u = t.imagem, let f = Foto(mensagem: ["urls": (t.versoes.isEmpty ? [u] : t.versoes).map(\.absoluteString)], pagina: t.pagina) {
            grupo([
                acao("Baixar imagem", "photo.badge.arrow.down") { aba.baixa([f]) },
                acao("Copiar link da imagem", "doc.on.doc") { copia(u, aba) },
                acao("Compartilhar imagem", "square.and.arrow.up") { compartilha(u) },
            ])
        } else if let d = t.dados {
            grupo([acao("Salvar imagem", "photo.badge.arrow.down") { aba.salva(dados: d) }])
        }
        if let l = t.link {
            var i = [acao("Abrir em nova aba", "plus.square.on.square") { aba.dono?.nova(privada: aba.privada, url: l) }]
            if !aba.privada { i.append(acao("Abrir em aba privada", "eye.slash") { aba.dono?.nova(privada: true, url: l) }) }
            i.append(acao("Baixar o arquivo do link", "arrow.down.circle") { aba.baixa(l, pagina: t.pagina) })
            i.append(acao("Copiar link", "link") { copia(l, aba) })
            i.append(acao("Compartilhar link da página", "square.and.arrow.up") { compartilha(l) })
            grupo(i)
        }
        guard !grupos.isEmpty else { return nil }
        grupo([acao("Ver detalhes", "ellipsis.circle") { depois { aba.toque = t } }])
        return UIMenu(title: encurta(midias.first?.url ?? t.imagem ?? t.link), children: grupos)
    }

    private static func acao(_ nome: String, _ icone: String, _ faz: @escaping @MainActor () -> Void) -> UIAction {
        UIAction(title: nome, image: UIImage(systemName: icone)) { _ in faz() }
    }

    /// Links de live passam de mil letras: mostra o começo e o fim.
    private static func encurta(_ u: URL?) -> String {
        let t = u?.absoluteString ?? ""
        return t.count > 130 ? "\(t.prefix(75))…\(t.suffix(50))" : t
    }

    private static func copia(_ u: URL, _ aba: Aba) {
        UIPasteboard.general.string = u.absoluteString
        aba.aviso = "Link copiado"
    }

    /// Só abre outra tela depois que o menu fechar.
    private static func depois(_ faz: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            faz()
        }
    }

    private static func compartilha(_ u: URL) {
        depois { Dialogo.topo()?.present(UIActivityViewController(activityItems: [u], applicationActivities: nil), animated: true) }
    }
}

/// Ponto invisível de onde o menu sai. Some quando o menu fecha.
private final class Ancora: UIButton {
    override func contextMenuInteraction(_ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        if let animator { animator.addCompletion { [weak self] in self?.removeFromSuperview() } } else { removeFromSuperview() }
    }
}

/// Só anota onde o dedo encostou; desiste na hora e não atrapalha a página.
final class Dedo: UIGestureRecognizer {
    private(set) var ultimo: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let v = view, let t = touches.first { ultimo = t.location(in: v) }
        state = .failed
    }
}

/// Embaixo do endereço: avisa que a página tem um vídeo pronto para tocar ou baixar, sem precisar segurar o dedo nele.
struct FaixaDoVideo: View {
    let aba: Aba

    private var midia: Midia? {
        guard !aba.faixaFechada, !aba.recolhida, !aba.mira, Tocador.shared.faixa == nil else { return nil }
        return aba.achados.principais.first { m in
            !m.protegida && !m.suposta && !m.buscada && (m.tipo == .hls || m.tipo == .video && (m.duracao >= 10 || m.aoVivo))
        }
    }

    var body: some View {
        if let m = midia {
            HStack(spacing: 0) {
                Button { aba.faixaFechada = true } label: { icone("xmark").foregroundStyle(Cores.apagado) }.accessibilityLabel("Dispensar aviso do vídeo")
                Image(systemName: m.aoVivo ? "dot.radiowaves.left.and.right" : "waveform").foregroundStyle(m.aoVivo ? Cores.alerta : Cores.ouro)
                Text(m.aoVivo ? "Ao vivo nesta página" : "Vídeo nesta página").font(.footnote.weight(.semibold)).lineLimit(1).padding(.leading, 8)
                Spacer(minLength: 4)
                Button {
                    if m.aoVivo { aba.grava(m) } else if m.tipo == .hls { aba.escolheQualidade = m } else { aba.baixa(m) }
                } label: { icone(m.aoVivo ? "record.circle" : "arrow.down.to.line") }
                    .accessibilityLabel(m.aoVivo ? "Gravar a live da página" : "Baixar o vídeo da página")
                Button { aba.toca(m) } label: { icone("arrow.up.left.and.arrow.down.right") }.accessibilityLabel("Abrir o vídeo da página no player")
            }
            .foregroundStyle(Cores.texto)
            .overlay(alignment: .top) { Cores.texto.opacity(0.1).frame(height: 1).padding(.horizontal, 16) }
            .transition(.opacity)
        }
    }

    private func icone(_ nome: String) -> some View {
        Image(systemName: nome).font(.subheadline.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
    }
}
