import AVFoundation
import CoreImage
import Nucleo
import UIKit

/// Miniaturas das mídias. Mostra a capa do site na hora e troca por um quadro de verdade do vídeo.
/// Ao tirar o quadro, confirma se o link toca, se é ao vivo e o tamanho da imagem.
@MainActor
@Observable
final class Vitrine {
    private(set) var fotos: [String: UIImage] = [:]
    private(set) var vendo: Set<String> = []
    /// Links que não abriram fora da página
    private(set) var mudos: Set<String> = []
    @ObservationIgnored private var feitas: Set<String> = []
    /// Um vídeo por vez: há sites que só aceitam uma conexão
    @ObservationIgnored private var ocupada = false

    func olha(_ m: Midia, na aba: Aba) async {
        guard !feitas.contains(m.id), !vendo.contains(m.id) else { return }
        vendo.insert(m.id)
        defer { vendo.remove(m.id) }
        let p = await aba.pedido(m.url, pagina: m.pagina)
        if let capa = m.capa, let i = await Self.imagem(capa, p) { fotos[m.id] = i }
        guard !m.protegida, m.tipo == .hls || m.tipo == .video else { feitas.insert(m.id); return }
        while ocupada {
            try? await Task.sleep(for: .milliseconds(150))
            if Task.isCancelled { return }
        }
        ocupada = true
        defer { ocupada = false }
        p.cookies.forEach { HTTPCookieStorage.shared.setCookie($0) }
        let q = await Self.quadro(Baixador.video(m.url, pagina: p.pagina, agente: p.agente))
        if Task.isCancelled { return }
        feitas.insert(m.id)
        if let i = q.imagem { fotos[m.id] = i }
        if q.falhou { mudos.insert(m.id) }
        aba.achados.confirma(m.id, aoVivo: q.aoVivo, largura: q.largura, altura: q.altura, duracao: q.duracao)
    }

    private static func imagem(_ url: URL, _ p: Pedido) async -> UIImage? {
        var r = URLRequest(url: url, timeoutInterval: 10)
        if let a = p.agente { r.setValue(a, forHTTPHeaderField: "User-Agent") }
        if let o = p.pagina { r.setValue(o.absoluteString, forHTTPHeaderField: "Referer") }
        guard let (d, _) = try? await URLSession.shared.data(for: r) else { return nil }
        guard let i = UIImage(data: d), i.size.width > 0 else { return nil }
        return await i.byPreparingThumbnail(ofSize: CGSize(width: 640, height: 640 * i.size.height / i.size.width))
    }

    private struct Quadro {
        var imagem: UIImage?
        var aoVivo = false
        var largura = 0
        var altura = 0
        var duracao = 0.0
        var falhou = false
    }

    /// Toca mudo e escondido até aparecer uma imagem. É o único jeito que serve também para HLS e ao vivo.
    private static func quadro(_ video: AVURLAsset) async -> Quadro {
        var q = Quadro()
        let item = AVPlayerItem(asset: video)
        item.preferredPeakBitRate = 1_500_000
        item.preferredForwardBufferDuration = 2
        let saida = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)])
        item.add(saida)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.play()
        defer {
            player.pause()
            player.replaceCurrentItem(with: nil)
        }
        var escuros = 0
        for _ in 0..<60 {
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return q }
            if item.status == .failed { q.falhou = true; return q }
            let t = item.currentTime()
            guard item.status == .readyToPlay, saida.hasNewPixelBuffer(forItemTime: t),
                  let b = saida.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) else { continue }
            let c = CIImage(cvPixelBuffer: b)
            guard let g = CIContext().createCGImage(c, from: c.extent) else { continue }
            q.imagem = UIImage(cgImage: g)
            q.aoVivo = item.duration.isIndefinite
            q.duracao = item.duration.seconds.isFinite ? item.duration.seconds : 0
            q.largura = Int(item.presentationSize.width)
            q.altura = Int(item.presentationSize.height)
            // Muito vídeo começa numa tela preta: espera um pouco por uma imagem melhor
            escuros += 1
            if !escura(c) || escuros > 12 { return q }
        }
        return q
    }

    private static func escura(_ c: CIImage) -> Bool {
        guard let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: c, kCIInputExtentKey: CIVector(cgRect: c.extent)]), let s = f.outputImage else { return false }
        var p = [UInt8](repeating: 0, count: 4)
        CIContext().render(s, toBitmap: &p, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return Int(p[0]) + Int(p[1]) + Int(p[2]) < 30
    }
}
