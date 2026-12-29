import AVFoundation
import AVKit
import MediaPlayer
import Nucleo
import SwiftUI

struct Faixa: Identifiable, Equatable {
    let id = UUID()
    var titulo: String
    var video: AVURLAsset
    var soAudio = false
    /// Cópia aberta do cofre: some quando o player fecha
    var temporario: URL?
}

/// Player do Garimpo: fila, repetir, velocidade, legendas, PiP, tela de bloqueio e som em segundo plano.
@MainActor
@Observable
final class Tocador: NSObject {
    static let shared = Tocador()

    enum Repetir: CaseIterable { case nao, uma, todas }

    private(set) var fila: [Faixa] = []
    private(set) var indice = 0
    private(set) var tocando = false
    private(set) var tempo = 0.0
    private(set) var duracao = 0.0
    private(set) var aoVivo = false
    private(set) var erro: String?
    private(set) var naTela = false
    private(set) var emPiP = false
    /// Legendas que já vêm no vídeo
    private(set) var embutidas: [AVMediaSelectionOption] = []
    var embutida: AVMediaSelectionOption? { didSet { escolheEmbutida() } }
    var legendas: [Legenda] = []
    var repetir = Repetir.nao
    var velocidade: Float = 1 { didSet { player.defaultRate = velocidade; if tocando { player.rate = velocidade }; publica() } }

    var faixa: Faixa? { fila.indices.contains(indice) ? fila[indice] : nil }
    var tocaDoCofre: Bool { fila.contains { $0.temporario != nil } }
    var legendaAgora: String { Legendas.agora(legendas, tempo) }

    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored let camada = AVPlayerLayer()
    @ObservationIgnored private var pip: AVPictureInPictureController?
    @ObservationIgnored private var tela: UIViewController?
    @ObservationIgnored private var olheiros: [NSKeyValueObservation] = []
    @ObservationIgnored private var olhaItem: NSKeyValueObservation?
    @ObservationIgnored private var grupo: AVMediaSelectionGroup?

    private override init() {
        super.init()
        camada.player = player
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        if AVPictureInPictureController.isPictureInPictureSupported() {
            pip = AVPictureInPictureController(playerLayer: camada)
            pip?.canStartPictureInPictureAutomaticallyFromInline = true
            pip?.delegate = self
        }
        player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.andou(t.seconds) }
        }
        olheiros = [player.observe(\.timeControlStatus) { [weak self] p, _ in
            Task { @MainActor in
                self?.tocando = p.timeControlStatus != .paused
                self?.publica()
            }
        }]
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] n in
            let item = n.object as? AVPlayerItem
            MainActor.assumeIsolated { if item === self?.player.currentItem { self?.acabou() } }
        }
        comandos()
    }

    // MARK: Abrir

    func toca(_ faixas: [Faixa], de inicio: Int = 0) {
        guard !faixas.isEmpty else { return }
        limpa()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        fila = faixas
        abre(min(inicio, faixas.count - 1))
        mostra()
    }

    func toca(_ video: AVURLAsset, titulo: String) { toca([Faixa(titulo: titulo, video: video)]) }

    private func abre(_ i: Int) {
        indice = i
        guard let f = faixa else { return }
        aoVivo = false
        (tempo, duracao, erro, legendas, embutidas, embutida, grupo) = (0, 0, nil, [], [], nil, nil)
        let item = AVPlayerItem(asset: f.video)
        olhaItem = item.observe(\.status) { [weak self] item, _ in
            Task { @MainActor in
                guard item === self?.player.currentItem else { return }
                if item.status == .failed { self?.erro = item.error?.localizedDescription ?? "Este formato não toca no iPhone." }
                if item.status == .readyToPlay { self?.duracao = item.duration.seconds.isFinite ? item.duration.seconds : 0; self?.aoVivo = item.duration.isIndefinite; self?.publica() }
            }
        }
        player.replaceCurrentItem(with: item)
        player.defaultRate = velocidade
        player.play()
        // Legenda com o mesmo nome do vídeo entra sozinha
        if f.video.url.isFileURL {
            for final in ["srt", "vtt"] {
                if let d = try? Data(contentsOf: f.video.url.deletingPathExtension().appendingPathExtension(final)) { legendas = Legendas.le(d); break }
            }
        }
        Task {
            guard let g = try? await f.video.loadMediaSelectionGroup(for: .legible), f == faixa else { return }
            grupo = g
            embutidas = g.options.filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
        }
        publica()
    }

    private func escolheEmbutida() {
        guard let grupo else { return }
        player.currentItem?.select(embutida, in: grupo)
    }

    // MARK: Controles

    func alterna() { tocando ? player.pause() : player.play() }
    func pula(_ s: Double) { vai(tempo + s) }

    func vai(_ s: Double) {
        let t = max(0, duracao > 0 ? min(s, duracao) : s)
        tempo = t
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        publica()
    }

    /// Depois de pausar uma transmissão, pula para o que está passando agora.
    func voltaAoVivo() {
        player.seek(to: .positiveInfinity)
        player.play()
    }

    var temProxima: Bool { indice + 1 < fila.count || repetir == .todas }
    func proxima() {
        if indice + 1 < fila.count { abre(indice + 1) } else if repetir == .todas { abre(0) }
    }
    func anterior() { if tempo > 4 || indice == 0 { vai(0) } else { abre(indice - 1) } }
    func escolhe(_ f: Faixa) { if let i = fila.firstIndex(of: f) { abre(i) } }
    func embaralha() {
        guard let f = faixa else { return }
        fila = [f] + fila.filter { $0 != f }.shuffled()
        indice = 0
    }
    func alternaPiP() { emPiP ? pip?.stopPictureInPicture() : pip?.startPictureInPicture() }
    var podePiP: Bool { pip != nil && !(faixa?.soAudio ?? true) }

    private func andou(_ t: Double) {
        if t.isFinite { tempo = t }
    }

    private func acabou() {
        if repetir == .uma { vai(0); player.play() } else if temProxima { proxima() }
    }

    // MARK: Tela

    func mostra() { mostra(tentativas: 20) }

    /// Com uma folha ainda fechando não dá para abrir nada por cima: espera ela sair.
    private func mostra(tentativas: Int) {
        guard !naTela, faixa != nil else { return }
        guard let topo = Dialogo.topo() else {
            guard tentativas > 0 else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                mostra(tentativas: tentativas - 1)
            }
            return
        }
        let t = UIHostingController(rootView: TelaDoPlayer())
        t.modalPresentationStyle = .fullScreen
        t.view.backgroundColor = .black
        tela = t
        naTela = true
        topo.present(t, animated: true)
    }

    /// Guarda a tela e segue tocando (o mini player fica na barra).
    func esconde() {
        naTela = false
        tela?.dismiss(animated: true)
        tela = nil
    }

    func fecha() {
        esconde()
        if emPiP { pip?.stopPictureInPicture() }
        limpa()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func limpa() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        for f in fila { if let t = f.temporario { try? FileManager.default.removeItem(at: t) } }
        fila = []
        indice = 0
    }

    // MARK: Tela de bloqueio

    private func publica() {
        guard let f = faixa else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            // Vídeo do cofre não mostra o nome na tela de bloqueio
            MPMediaItemPropertyTitle: f.temporario == nil ? f.titulo : "Garimpo",
            MPMediaItemPropertyPlaybackDuration: duracao,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: tempo,
            MPNowPlayingInfoPropertyIsLiveStream: aoVivo,
            MPNowPlayingInfoPropertyPlaybackRate: tocando ? Double(velocidade) : 0,
        ]
    }

    private func comandos() {
        let c = MPRemoteCommandCenter.shared()
        func liga(_ comando: MPRemoteCommand, _ faz: @escaping @MainActor (Tocador) -> Void) {
            comando.addTarget { _ in
                Task { @MainActor in faz(.shared) }
                return .success
            }
        }
        liga(c.playCommand) { $0.player.play() }
        liga(c.pauseCommand) { $0.player.pause() }
        liga(c.togglePlayPauseCommand) { $0.alterna() }
        liga(c.nextTrackCommand) { $0.proxima() }
        liga(c.previousTrackCommand) { $0.anterior() }
        c.changePlaybackPositionCommand.addTarget { e in
            guard let p = (e as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in Tocador.shared.vai(p) }
            return .success
        }
    }
}

extension Tocador: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor in emPiP = true; esconde() }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        Task { @MainActor in emPiP = false }
    }

    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler pronto: @escaping (Bool) -> Void) {
        Task { @MainActor in
            mostra()
            pronto(true)
        }
    }
}
