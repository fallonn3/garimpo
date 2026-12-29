import AVKit

/// Player do iPhone por cima de qualquer tela, com PiP e som em segundo plano.
@MainActor
final class Tocador: NSObject, AVPlayerViewControllerDelegate {
    static let shared = Tocador()
    private var tela: AVPlayerViewController?

    func toca(_ video: AVURLAsset, titulo: String) {
        guard let topo = Dialogo.topo() else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        tela?.player?.pause()

        let item = AVPlayerItem(asset: video)
        let nome = AVMutableMetadataItem()
        nome.identifier = .commonIdentifierTitle
        nome.value = titulo as NSString
        nome.extendedLanguageTag = "und"
        item.externalMetadata = [nome] // aparece na tela de bloqueio

        let t = AVPlayerViewController()
        t.player = AVPlayer(playerItem: item)
        t.allowsPictureInPicturePlayback = true
        t.canStartPictureInPictureAutomaticallyFromInline = true
        t.speeds = AVPlaybackSpeed.systemDefaultSpeeds
        t.delegate = self
        tela = t
        topo.present(t, animated: true) { t.player?.play() }
    }

    func toca(_ item: Item) {
        guard let a = item.arquivo else { return }
        toca(AVURLAsset(url: a), titulo: item.nome)
    }

    /// Saiu do PiP: volta para a tela cheia.
    func playerViewController(_ playerViewController: AVPlayerViewController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        guard playerViewController.presentingViewController == nil, let topo = Dialogo.topo() else { return completionHandler(true) }
        topo.present(playerViewController, animated: true) { completionHandler(true) }
    }
}
