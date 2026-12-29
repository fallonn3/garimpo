import Nucleo
import UIKit
import WebKit

/// Mira, fotos da página e recorte da tela.
extension Aba {
    func alternaMira() {
        mira.toggle()
        recolhida = false
        ordena(mira ? "mira1" : "mira0")
    }

    func ordena(_ o: String) { Task { _ = try? await chama("garimpo.ordem(o)", ["o": o]) } }

    func pedeFotos() {
        fotos = []
        ordena("fotos")
    }

    /// Desce até o fim para o site carregar mais, e lê de novo.
    func procuraMaisFotos() async {
        _ = try? await chama("return await garimpo.rola()")
        pedeFotos()
    }

    func recebe(_ corpo: [String: Any]) {
        let pagina = (corpo["pagina"] as? String).flatMap { URL(string: $0) }
        var ja = Set(fotos.map(\.id))
        let novas = (corpo["fotos"] as? [[String: Any]] ?? []).prefix(600).compactMap { Foto(mensagem: $0, pagina: pagina) }.filter { ja.insert($0.id).inserted }
        fotos = Array((fotos + novas).prefix(1500))
    }

    /// Baixa cada foto na maior versão que existir.
    func baixa(_ escolhidas: [Foto]) {
        aviso = escolhidas.count == 1 ? "Procurando a maior versão…" : "Procurando a maior versão de \(escolhidas.count) fotos…"
        Task {
            guard let primeira = escolhidas.first else { return }
            let agente = await pedido(primeira.urls[0]).agente
            var fila = escolhidas[...]
            while !fila.isEmpty {
                let grupo = fila.prefix(4)
                fila = fila.dropFirst(4)
                await withTaskGroup(of: (Foto, URL).self) { g in
                    for f in grupo { g.addTask { (f, await MelhorFoto.procura(f.tentativas, agente: agente, pagina: f.pagina)?.url ?? f.urls[0]) } }
                    for await (f, u) in g { Baixador.shared.adiciona(await pedido(u, pagina: f.pagina, categoria: .imagem)) }
                }
            }
            aviso = escolhidas.count == 1 ? "Baixando" : "Baixando \(escolhidas.count) fotos"
        }
    }

    /// Foto que veio como conteúdo, sem endereço.
    func salva(dados: String) {
        guard let v = dados.firstIndex(of: ",") else { return }
        let corpo = String(dados[dados.index(after: v)...])
        // Sem "base64" o conteúdo é o próprio texto, com os símbolos trocados por %
        guard let d = dados[..<v].contains("base64") ? Data(base64Encoded: corpo, options: .ignoreUnknownCharacters) : corpo.removingPercentEncoding?.data(using: .utf8) else {
            aviso = "Não deu para ler esta imagem."
            return
        }
        let mime = dados.dropFirst(5).prefix { $0 != ";" && $0 != "," }
        let final = ["image/png": "png", "image/jpeg": "jpg", "image/gif": "gif", "image/webp": "webp", "image/svg+xml": "svg", "image/avif": "avif"][String(mime)] ?? "png"
        guarda(d, final: final)
    }

    /// Último recurso: fotografa o pedaço da página que estava embaixo do dedo.
    func salvaRecorte(_ quadro: CGRect?) {
        guard let web else { return }
        let c = WKSnapshotConfiguration()
        if let q = quadro?.intersection(web.bounds), !q.isEmpty { c.rect = q }
        Task {
            guard let i = try? await web.takeSnapshot(configuration: c), let d = i.pngData() else { aviso = "Não deu para recortar."; return }
            guarda(d, final: "png")
        }
    }

    private func guarda(_ d: Data, final: String) {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(NomeDeArquivo.monta(titulo: nome, sugerido: "captura." + final, url: URL(string: "https://x/")!, mime: nil))
        try? d.write(to: u)
        aviso = Baixador.shared.importa(u, move: true, pagina: url) ? "Salvo nos downloads" : "Não deu para salvar."
    }
}
