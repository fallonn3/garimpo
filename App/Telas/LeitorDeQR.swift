import AVFoundation
import SwiftUI

struct LeitorDeQR: View {
    @Environment(\.dismiss) private var sai
    let abre: (String) -> Void
    @State private var lido: String?
    @State private var semCamera = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Color.black.ignoresSafeArea()
                if semCamera {
                    ContentUnavailableView("Sem câmera", systemImage: "camera.fill", description: Text("Libere a câmera em Ajustes do iPhone, Garimpo."))
                        .foregroundStyle(.white).environment(\.colorScheme, .dark)
                } else {
                    Lente(achou: { if lido == nil { lido = $0 } }, falhou: { semCamera = true }).ignoresSafeArea()
                    RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Cores.ouro, lineWidth: 3)
                        .frame(width: 240, height: 240).frame(maxHeight: .infinity).allowsHitTesting(false)
                }
                if let lido {
                    // Mostra antes de abrir: QR colado na rua pode levar a golpe
                    VStack(spacing: 14) {
                        Text(lido).font(.subheadline).lineLimit(4).frame(maxWidth: .infinity, alignment: .leading)
                        HStack {
                            Button("Ler outro") { self.lido = nil }
                            Spacer()
                            Button("Copiar") { UIPasteboard.general.string = lido; sai() }
                            Button("Abrir") { abre(lido) }.buttonStyle(.borderedProminent).foregroundStyle(Cores.fundo)
                        }
                    }
                    .foregroundStyle(Cores.texto)
                    .padding(18)
                    .background(Cores.cartao, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .padding(16)
                }
            }
            .sensoryFeedback(.success, trigger: lido) { _, n in n != nil }
            .navigationTitle("Ler QR code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fechar") { sai() } } }
        }
    }
}

private struct Lente: UIViewRepresentable {
    let achou: (String) -> Void
    let falhou: () -> Void

    final class Vista: UIView, AVCaptureMetadataOutputObjectsDelegate {
        let sessao = AVCaptureSession()
        var achou: ((String) -> Void)?
        private let fila = DispatchQueue(label: "garimpo.qr")
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        func liga() -> Bool {
            guard let c = AVCaptureDevice.default(for: .video), let e = try? AVCaptureDeviceInput(device: c), sessao.canAddInput(e) else { return false }
            sessao.addInput(e)
            let s = AVCaptureMetadataOutput()
            guard sessao.canAddOutput(s) else { return false }
            sessao.addOutput(s)
            s.setMetadataObjectsDelegate(self, queue: .main)
            guard s.availableMetadataObjectTypes.contains(.qr) else { return false }
            s.metadataObjectTypes = [.qr]
            let l = layer as! AVCaptureVideoPreviewLayer
            l.session = sessao
            l.videoGravity = .resizeAspectFill
            let sessao = sessao
            fila.async { sessao.startRunning() }
            return true
        }

        func desliga() {
            let sessao = sessao
            fila.async { sessao.stopRunning() }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objetos: [AVMetadataObject], from connection: AVCaptureConnection) {
            if let t = (objetos.first as? AVMetadataMachineReadableCodeObject)?.stringValue { achou?(t) }
        }
    }

    func makeUIView(context: Context) -> Vista {
        let v = Vista()
        v.achou = achou
        Task { @MainActor in
            if await !AVCaptureDevice.requestAccess(for: .video) || !v.liga() { falhou() }
        }
        return v
    }

    func updateUIView(_ v: Vista, context: Context) { v.achou = achou }
    static func dismantleUIView(_ v: Vista, coordinator: ()) { v.desliga() }
}
