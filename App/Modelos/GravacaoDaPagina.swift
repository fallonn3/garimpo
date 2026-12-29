import AVFoundation
import Nucleo
import SwiftUI

/// Vai juntando no disco os pedaços que a página grava do próprio vídeo.
@MainActor
@Observable
final class GravacaoDaPagina {
    /// Quantas estão andando: enquanto houver uma, a tela não apaga
    static private(set) var andando = 0

    @ObservationIgnored fileprivate(set) var id: String?
    fileprivate(set) var inicio: Date?
    fileprivate(set) var bytes = 0
    fileprivate(set) var som = true
    fileprivate(set) var parando = false
    @ObservationIgnored fileprivate var arquivo: URL?
    @ObservationIgnored fileprivate let titulo: String
    @ObservationIgnored fileprivate let pagina: URL?
    @ObservationIgnored private var saida: FileHandle?

    fileprivate init(titulo: String, pagina: URL?) { (self.titulo, self.pagina) = (titulo, pagina) }

    fileprivate func comeca(id: String, som: Bool, tipo: String) -> Bool {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("gravacao-\(UUID().uuidString)." + (tipo.contains("webm") ? "webm" : "mp4"))
        guard FileManager.default.createFile(atPath: u.path, contents: nil), let s = try? FileHandle(forWritingTo: u) else { return false }
        (self.id, self.som, arquivo, saida, inicio) = (id, som, u, s, Date())
        Self.andando += 1
        UIApplication.shared.isIdleTimerDisabled = true
        return true
    }

    /// Falso = disco cheio.
    fileprivate func junta(_ d: Data) -> Bool {
        guard let saida else { return false }
        do { try saida.write(contentsOf: d) } catch { return false }
        bytes += d.count
        return true
    }

    fileprivate func fecha() -> URL? {
        guard saida != nil else { return nil }
        try? saida?.close()
        saida = nil
        Self.andando -= 1
        if Self.andando == 0 { UIApplication.shared.isIdleTimerDisabled = false }
        guard bytes > 0 else { if let arquivo { try? FileManager.default.removeItem(at: arquivo) }; return nil }
        return arquivo
    }

    /// A página grava em fatias; reorganizado, o arquivo mostra a duração e vai para o app Fotos.
    fileprivate static func arruma(_ u: URL) async -> URL {
        guard u.pathExtension == "mp4", let s = AVAssetExportSession(asset: AVURLAsset(url: u), presetName: AVAssetExportPresetPassthrough) else { return u }
        let novo = u.deletingLastPathComponent().appendingPathComponent("pronta-" + u.lastPathComponent)
        s.outputURL = novo
        s.outputFileType = .mp4
        await s.export()
        guard s.status == .completed else { try? FileManager.default.removeItem(at: novo); return u }
        try? FileManager.default.removeItem(at: u)
        return novo
    }
}

extension Aba {
    func gravaDaPagina() {
        guard gravacao == nil, web != nil else { return }
        let g = GravacaoDaPagina(titulo: nome, pagina: url)
        gravacao = g
        recolhida = false
        ordena("grava1")
        Task {
            try? await Task.sleep(for: .seconds(4))
            guard gravacao === g, g.id == nil else { return }
            gravacao = nil
            aviso = "Não achei um vídeo tocando. Dê play e tente de novo."
        }
    }

    func paraGravacaoDaPagina() {
        guard let g = gravacao, !g.parando else { return }
        g.parando = true
        ordena("grava0")
        // A página pode não responder: guarda o que já chegou
        Task {
            try? await Task.sleep(for: .seconds(4))
            if gravacao === g { guardaGravacao() }
        }
    }

    /// Só vale o que a pessoa mandou gravar; a página não consegue começar sozinha.
    func recebeGravacao(_ m: [String: Any]) {
        guard let g = gravacao, let id = m["id"] as? String, id.count < 40, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return }
        let estado = m["estado"] as? String
        if g.id == nil {
            if estado == "comecou" {
                guard g.comeca(id: id, som: m["som"] as? Bool ?? false, tipo: m["tipo"] as? String ?? "") else { gravacao = nil; aviso = "Não deu para começar a gravar."; return }
                ordena("fica:" + id)
            } else if estado == "erro" {
                gravacao = nil
                aviso = switch m["motivo"] as? String {
                case "drm": "Vídeo protegido (DRM): o Garimpo não grava."
                case "outro-site": "Este vídeo vem de outro site, que não deixa gravar a imagem."
                default: "Não deu para gravar este vídeo."
                }
            }
            return
        }
        guard g.id == id else { return }
        if estado == "dados", let t = m["dados"] as? String, let d = Data(base64Encoded: t) {
            if !g.junta(d) || g.bytes > 8_000_000_000 { paraGravacaoDaPagina() }
        } else if estado == "fim" {
            guardaGravacao()
        }
    }

    /// Fecha o arquivo e leva para os downloads. Também serve quando a página muda no meio.
    func guardaGravacao() {
        guard let g = gravacao else { return }
        gravacao = nil
        guard let u = g.fecha() else { return }
        aviso = "Guardando a gravação…"
        Task {
            let pronta = await GravacaoDaPagina.arruma(u)
            let certo = pronta.deletingLastPathComponent().appendingPathComponent(NomeDeArquivo.monta(titulo: g.titulo + " gravado", sugerido: "gravacao." + pronta.pathExtension, url: URL(string: "https://x/")!, mime: nil))
            try? FileManager.default.removeItem(at: certo)
            let vai = (try? FileManager.default.moveItem(at: pronta, to: certo)) != nil ? certo : pronta
            aviso = Baixador.shared.importa(vai, move: true, pagina: g.pagina) ? "Gravação salva nos downloads" : "Não deu para salvar a gravação."
        }
    }
}

/// Acima da barra enquanto grava: tempo, tamanho e o botão de parar.
struct FaixaDaGravacao: View {
    let aba: Aba
    let gravacao: GravacaoDaPagina

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "record.circle").foregroundStyle(Cores.alerta).symbolEffect(.pulse)
            VStack(alignment: .leading, spacing: 2) {
                if let i = gravacao.inicio {
                    HStack(spacing: 6) {
                        Text("Gravando")
                        Text(i, style: .timer).monospacedDigit()
                    }
                    .font(.subheadline.weight(.semibold))
                    Text((gravacao.som ? "" : "Sem som · ") + ByteCountFormatter.string(fromByteCount: Int64(gravacao.bytes), countStyle: .file) + " · fique nesta aba")
                        .font(.caption).foregroundStyle(Cores.apagado)
                } else {
                    Text("Preparando a gravação…").font(.subheadline.weight(.semibold))
                }
            }
            Spacer(minLength: 0)
            Button { aba.paraGravacaoDaPagina() } label: {
                Image(systemName: "stop.fill").foregroundStyle(Cores.alerta).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(BotaoVivo())
            .disabled(gravacao.inicio == nil || gravacao.parando)
            .accessibilityLabel("Parar a gravação da página")
        }
        .foregroundStyle(Cores.texto)
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 4)
        .vidro(Capsule())
        .padding(.horizontal, 12).padding(.top, 8)
    }
}
