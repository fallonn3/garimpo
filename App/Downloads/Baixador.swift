import AVFoundation
import Nucleo
import SwiftUI

/// Um item do gerenciador. Fica salvo em disco, então sobrevive ao app fechar.
struct Item: Codable, Identifiable, Equatable {
    enum Estado: String, Codable { case fila, baixando, pausado, pronto, falhou }

    var id = UUID()
    var url: URL
    var pagina: URL?
    var titulo: String
    var nome: String
    var categoria: Categoria
    var hls = false
    /// HLS que vira MP4: baixa com o app aberto
    var mp4 = false
    /// Qualidade escolhida no HLS (bits por segundo); nil = a melhor
    var banda: Int?
    var estado = Estado.fila
    var bytes: Int64 = 0
    var total: Int64 = 0
    /// 0 a 1; no HLS vem do tempo de vídeo já baixado
    var parte = 0.0
    /// Caminho a partir da pasta do app (a pasta em si muda de lugar a cada atualização)
    var caminho: String?
    /// Pasta da biblioteca; vazio = solto
    var pasta = ""
    var agente: String?
    var erro: String?
    /// Gravação de uma transmissão ao vivo, e quanto já gravou. Opcionais: listas antigas não têm
    var vivo: Bool?
    var segundos: Double?
    var criado = Date()

    var arquivo: URL? { caminho.map { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent($0) } }
    var andando: Bool { estado == .fila || estado == .baixando || estado == .pausado }
}

/// O que se quer baixar, com o que o site exige para entregar o arquivo.
struct Pedido {
    var url: URL
    var pagina: URL?
    var titulo = ""
    var hls = false
    var mp4 = false
    var vivo = false
    var banda: Int?
    /// Veio de um vídeo, áudio ou foto: se o servidor devolver uma página, é erro
    var categoria: Categoria?
    var agente: String?
    var cookies: [HTTPCookie] = []
}

/// Gerenciador de downloads: fila, pausa, retomada e segundo plano.
@MainActor
@Observable
final class Baixador {
    static let shared = Baixador()

    private(set) var itens: [Item] = []
    /// Bytes por segundo de cada download em andamento
    private(set) var velocidade: [UUID: Double] = [:]

    @ObservationIgnored var avisaSistema: (() -> Void)?
    @ObservationIgnored private let ouvinte = Ouvinte()
    @ObservationIgnored private var arquivos: URLSession!
    @ObservationIgnored private var videos: AVAssetDownloadURLSession!
    @ObservationIgnored private var tarefas: [UUID: URLSessionTask] = [:]
    @ObservationIgnored private var montagens: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var interruptores: [UUID: Interruptor] = [:]
    @ObservationIgnored private var medida: [UUID: (hora: Date, bytes: Int64)] = [:]
    @ObservationIgnored private var ultimaGravacao = Date.distantPast

    private static let aoMesmoTempo = 3
    private static let banco = URL.applicationSupportDirectory.appending(path: "downloads.json")
    private static let retomadas = URL.applicationSupportDirectory.appending(path: "retomadas", directoryHint: .isDirectory)
    private static let pedacos = URL.applicationSupportDirectory.appending(path: "pedacos", directoryHint: .isDirectory)
    static let pasta = URL.documentsDirectory

    private init() {
        if let d = try? Data(contentsOf: Self.banco), let lidos = try? JSONDecoder().decode([Item].self, from: d) { itens = lidos }
        try? FileManager.default.createDirectory(at: Self.retomadas, withIntermediateDirectories: true)

        let c = URLSessionConfiguration.background(withIdentifier: "garimpo.arquivos")
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        c.httpCookieStorage = .shared
        arquivos = URLSession(configuration: c, delegate: ouvinte, delegateQueue: .main)

        let v = URLSessionConfiguration.background(withIdentifier: "garimpo.videos")
        v.sessionSendsLaunchEvents = true
        videos = AVAssetDownloadURLSession(configuration: v, assetDownloadDelegate: ouvinte, delegateQueue: .main)
        Task { await reencontra() }
    }

    var andando: [Item] { itens.filter { $0.andando || $0.estado == .falhou } }
    var ativos: Int { itens.filter { $0.estado == .baixando || $0.estado == .fila }.count }

    /// Média do que está baixando, para o anel do botão.
    var parteGeral: Double {
        let b = itens.filter { $0.estado == .baixando }
        return b.isEmpty ? 0 : b.map(\.parte).reduce(0, +) / Double(b.count)
    }

    // MARK: Ações

    func adiciona(_ p: Pedido) {
        // Guardados só enquanto houver download pendente (ver limpaCookies)
        p.cookies.forEach { HTTPCookieStorage.shared.setCookie($0) }
        let nome = p.hls
            ? NomeDeArquivo.monta(titulo: p.titulo.isEmpty ? "Vídeo" : p.titulo, sugerido: nil, url: URL(string: "https://x/")!, mime: nil)
            : NomeDeArquivo.monta(titulo: p.titulo, sugerido: nil, url: p.url, mime: nil)
        let categoria = p.hls ? .video : p.categoria ?? Categoria(final: p.url.pathExtension)
        itens.insert(Item(url: p.url, pagina: p.pagina, titulo: p.titulo, nome: nome, categoria: categoria, hls: p.hls && !p.mp4, mp4: p.mp4, banda: p.banda, agente: p.agente, vivo: p.vivo ? true : nil), at: 0)
        andaFila()
        salva()
    }

    func pausa(_ id: UUID) {
        guard let item = item(id), item.estado == .baixando || item.estado == .fila else { return }
        muda(id) { $0.estado = .pausado }
        velocidade[id] = nil
        medida[id] = nil
        if item.mp4 {
            montagens.removeValue(forKey: id)?.cancel()
            interruptores[id] = nil
        } else if item.hls {
            tarefas[id]?.suspend()
        } else if let t = tarefas.removeValue(forKey: id) as? URLSessionDownloadTask {
            t.cancel { dados in
                Task { @MainActor in Baixador.shared.guardaRetomada(dados, id) }
            }
        }
        andaFila()
        salva()
    }

    /// Termina a gravação ao vivo e monta o MP4 com o que já tem.
    func paraGravacao(_ id: UUID) {
        guard item(id)?.vivo == true else { return }
        if let i = interruptores[id] { return i.liga() }
        // Estava pausada: volta só para montar
        let i = Interruptor()
        i.liga()
        interruptores[id] = i
        continua(id)
    }

    func continua(_ id: UUID) {
        guard let item = item(id), item.estado == .pausado || item.estado == .falhou else { return }
        muda(id) { $0.estado = .fila; $0.erro = nil }
        andaFila()
        salva()
    }

    func apaga(_ id: UUID) {
        guard let item = item(id) else { return }
        itens.removeAll { $0.id == id }
        tarefas.removeValue(forKey: id)?.cancel()
        montagens.removeValue(forKey: id)?.cancel()
        velocidade[id] = nil
        medida[id] = nil
        try? FileManager.default.removeItem(at: retomada(id))
        try? FileManager.default.removeItem(at: pastaDePedacos(id))
        if let a = item.arquivo { try? FileManager.default.removeItem(at: a) }
        andaFila()
        salva()
    }

    // MARK: Biblioteca

    /// Pastas criadas, inclusive as vazias.
    var pastas: [String] {
        _ = itens // redesenha quando algo muda de lugar
        let d = (try? FileManager.default.contentsOfDirectory(at: Self.pasta, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        let reais = d.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false }.map(\.lastPathComponent)
        return Set(reais + itens.map(\.pasta).filter { !$0.isEmpty }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func criaPasta(_ nome: String) -> String? {
        let n = nome.replacingOccurrences(of: "/", with: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.newlines))
        guard !n.isEmpty else { return nil }
        try? FileManager.default.createDirectory(at: Self.pasta.appendingPathComponent(n), withIntermediateDirectories: true)
        return n
    }

    /// Só apaga pasta vazia: os arquivos dela voltam para o começo antes.
    func desfazPasta(_ nome: String) {
        for i in itens where i.pasta == nome { move(i.id, para: "") }
        let u = Self.pasta.appendingPathComponent(nome)
        if ((try? FileManager.default.contentsOfDirectory(atPath: u.path)) ?? []).isEmpty { try? FileManager.default.removeItem(at: u) }
        salva()
    }

    func move(_ id: UUID, para pasta: String) { poe(id, pasta: pasta, nome: nil) }

    func renomeia(_ id: UUID, _ nome: String) {
        guard let i = item(id) else { return }
        poe(id, pasta: i.pasta, nome: NomeDeArquivo.monta(titulo: nome, sugerido: i.nome, url: i.url, mime: nil))
    }

    private func poe(_ id: UUID, pasta: String, nome: String?) {
        guard let i = item(id), i.estado == .pronto, i.pasta != pasta || (nome != nil && nome != i.nome) else { return }
        // Vídeo que fica dentro do app não tem arquivo solto: só muda a etiqueta
        guard !i.hls, let de = i.arquivo else {
            muda(id) { $0.pasta = pasta; $0.nome = nome ?? $0.nome }
            return salva()
        }
        let destino = Self.pasta.appendingPathComponent(pasta, isDirectory: true)
        try? FileManager.default.createDirectory(at: destino, withIntermediateDirectories: true)
        let livre = NomeDeArquivo.livre(nome ?? i.nome) { FileManager.default.fileExists(atPath: destino.appendingPathComponent($0).path) }
        guard (try? FileManager.default.moveItem(at: de, to: destino.appendingPathComponent(livre))) != nil else { return }
        muda(id) { $0.pasta = pasta; $0.nome = livre; $0.caminho = "Documents/" + (pasta.isEmpty ? "" : pasta + "/") + livre }
        salva()
    }

    /// Põe na biblioteca um arquivo que veio de fora ou foi criado pelo app.
    @discardableResult
    func importa(_ origem: URL, move: Bool, pagina: URL? = nil) -> Bool {
        let entrou = origem.startAccessingSecurityScopedResource()
        defer { if entrou { origem.stopAccessingSecurityScopedResource() } }
        let nome = NomeDeArquivo.livre(origem.lastPathComponent) { FileManager.default.fileExists(atPath: Self.pasta.appendingPathComponent($0).path) }
        let destino = Self.pasta.appendingPathComponent(nome)
        do {
            try FileManager.default.createDirectory(at: Self.pasta, withIntermediateDirectories: true)
            if move { try FileManager.default.moveItem(at: origem, to: destino) } else { try FileManager.default.copyItem(at: origem, to: destino) }
        } catch { return false }
        registra(destino, pasta: "", pagina: pagina)
        salva()
        return true
    }

    private func registra(_ u: URL, pasta: String, pagina: URL? = nil) {
        let bytes = Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0), nome = u.lastPathComponent
        var i = Item(url: pagina ?? URL(string: "about:blank")!, pagina: pagina, titulo: "", nome: nome, categoria: Categoria(final: u.pathExtension))
        (i.estado, i.parte, i.bytes, i.total, i.pasta) = (.pronto, 1, bytes, bytes, pasta)
        i.caminho = "Documents/" + (pasta.isEmpty ? "" : pasta + "/") + nome
        itens.insert(i, at: 0)
    }

    /// Acerta a lista com o que mudou pelo app Arquivos.
    func sincroniza() {
        let fm = FileManager.default
        let antes = itens
        itens.removeAll { i in i.estado == .pronto && !(i.arquivo.map { fm.fileExists(atPath: $0.path) } ?? false) }
        let conhecidos = Set(itens.compactMap(\.caminho))
        for p in [""] + pastas {
            let d = (try? fm.contentsOfDirectory(at: Self.pasta.appendingPathComponent(p, isDirectory: true), includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: .skipsHiddenFiles)) ?? []
            for u in d where !((try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? true) {
                if !conhecidos.contains("Documents/" + (p.isEmpty ? "" : p + "/") + u.lastPathComponent) { registra(u, pasta: p) }
            }
        }
        if itens != antes { salva() }
    }

    // MARK: Fila

    private func andaFila() {
        while itens.filter({ $0.estado == .baixando }).count < Self.aoMesmoTempo,
              let proximo = itens.last(where: { $0.estado == .fila }) { // o mais antigo está no fim
            comeca(proximo)
        }
        limpaCookies()
    }

    private func comeca(_ item: Item) {
        let id = item.id
        muda(id) { $0.estado = .baixando }
        if let t = tarefas[id] { return t.resume() } // HLS pausado
        if item.mp4 { return comecaMP4(item) }

        let tarefa: URLSessionTask?
        if item.hls {
            // Se já tinha começado, continua do pedaço salvo
            let comecado = item.arquivo.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
            let video = comecado.map { AVURLAsset(url: $0) } ?? Self.video(item.url, pagina: item.pagina, agente: item.agente)
            // Pede a qualidade de banda igual ou logo acima; sem isso o iPhone pega a melhor
            let opcoes = item.banda.map { [AVAssetDownloadTaskMinimumRequiredMediaBitrateKey: $0] }
            tarefa = videos.makeAssetDownloadTask(asset: video, assetTitle: item.nome, assetArtworkData: nil, options: opcoes)
        } else if let dados = try? Data(contentsOf: retomada(id)) {
            tarefa = arquivos.downloadTask(withResumeData: dados)
        } else {
            var r = URLRequest(url: item.url)
            if let a = item.agente { r.setValue(a, forHTTPHeaderField: "User-Agent") }
            if let p = item.pagina { r.setValue(p.absoluteString, forHTTPHeaderField: "Referer") }
            tarefa = arquivos.downloadTask(with: r)
            muda(id) { $0.bytes = 0; $0.parte = 0 }
        }
        guard let tarefa else { return falha(id, "O iPhone não aceitou baixar este vídeo.") }
        tarefa.taskDescription = id.uuidString
        tarefas[id] = tarefa
        tarefa.resume()
    }

    private func comecaMP4(_ item: Item) {
        let id = item.id
        // Se sair do app, o iPhone dá uns segundos; depois continua quando abrir de novo
        let folga = UIApplication.shared.beginBackgroundTask(withName: "garimpo.mp4")
        montagens[id] = Task {
            defer { UIApplication.shared.endBackgroundTask(folga) }
            do {
                let pasta = pastaDePedacos(id)
                let chave = interruptores[id] ?? Interruptor()
                interruptores[id] = chave
                var trabalho = BaixaHLS(item: item, pasta: pasta) { parte, bytes in
                    Task { @MainActor in
                        Baixador.shared.andou(id, bytes: bytes, total: 0)
                        Baixador.shared.andou(id, parte: parte)
                    }
                }
                trabalho.parar = chave
                trabalho.gravou = { segundos, bytes in
                    Task { @MainActor in
                        Baixador.shared.andou(id, bytes: bytes, total: 0)
                        Baixador.shared.gravou(id, segundos)
                    }
                }
                let pronto = try await Task.detached { [trabalho] () async throws -> URL in
                    if item.vivo == true { return try await trabalho.grava() }
                    return try await trabalho.baixa()
                }.comCancelamento()
                guard self.item(id)?.estado == .baixando else { return }
                chegou(id, em: pronto, resposta: nil)
                try? FileManager.default.removeItem(at: pasta)
            } catch {
                guard self.item(id)?.estado == .baixando else { return }
                falha(id, error.localizedDescription)
            }
        }
    }

    private func pastaDePedacos(_ id: UUID) -> URL { Self.pedacos.appendingPathComponent(id.uuidString) }

    /// O app abriu de novo: religa os downloads que o iPhone continuou sozinho.
    private func reencontra() async {
        for t in await arquivos.allTasks + videos.allTasks {
            guard let id = Self.id(t), item(id) != nil else { t.cancel(); continue }
            if tarefas[id] == nil { tarefas[id] = t }
        }
        // Dá tempo de chegarem os avisos do que terminou com o app fechado
        try? await Task.sleep(for: .seconds(2))
        for i in itens where i.estado == .baixando && tarefas[i.id] == nil { muda(i.id) { $0.estado = .fila } }
        andaFila()
    }

    // MARK: Avisos que chegam das sessões

    fileprivate func andou(_ id: UUID, bytes: Int64, total: Int64) {
        guard item(id)?.estado == .baixando else { return }
        let agora = Date()
        if let m = medida[id] {
            let passou = agora.timeIntervalSince(m.hora)
            guard passou > 0.4 else { return } // não redesenha a tela à toa
            let v = Double(bytes - m.bytes) / passou
            velocidade[id] = velocidade[id].map { $0 * 0.6 + v * 0.4 } ?? v
        }
        medida[id] = (agora, bytes)
        muda(id) {
            $0.bytes = bytes
            $0.total = max(total, 0)
            if total > 0 { $0.parte = min(Double(bytes) / Double(total), 1) }
        }
        if agora.timeIntervalSince(ultimaGravacao) > 5 { salva() }
    }

    fileprivate func gravou(_ id: UUID, _ segundos: Double) {
        guard item(id)?.estado == .baixando else { return }
        muda(id) { $0.segundos = segundos }
    }

    fileprivate func andou(_ id: UUID, parte: Double) {
        guard item(id)?.estado == .baixando, parte.isFinite else { return }
        muda(id) { $0.parte = min(max(parte, 0), 1) }
    }

    /// O arquivo temporário some assim que esta função volta, então a mudança é feita já.
    fileprivate func chegou(_ id: UUID, em temporario: URL, resposta: URLResponse?) {
        guard let item = item(id) else { return }
        let http = resposta as? HTTPURLResponse
        if let c = http?.statusCode, !(200..<300).contains(c) {
            return falha(id, [401, 403, 410].contains(c) ? "O site recusou (\(c)). O link pode ter vencido: abra a página de novo." : "O site respondeu com erro \(c).")
        }
        let mime = resposta?.mimeType?.lowercased()
        if mime == "text/html", !["html", "htm"].contains(item.url.pathExtension.lowercased()) {
            return falha(id, "O link abre uma página, não um arquivo.")
        }
        let nome = NomeDeArquivo.livre(NomeDeArquivo.monta(titulo: item.titulo, sugerido: item.mp4 ? "video.mp4" : resposta?.suggestedFilename, url: item.url, mime: mime)) {
            FileManager.default.fileExists(atPath: Self.pasta.appendingPathComponent($0).path)
        }
        var destino = Self.pasta.appendingPathComponent(nome)
        do {
            try FileManager.default.createDirectory(at: Self.pasta, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: temporario, to: destino)
            var v = URLResourceValues()
            v.isExcludedFromBackup = true
            try? destino.setResourceValues(v)
        } catch {
            return falha(id, "Não deu para guardar: \(error.localizedDescription)")
        }
        let tamanho = (try? FileManager.default.attributesOfItem(atPath: destino.path)[.size] as? NSNumber)?.int64Value ?? item.bytes
        try? FileManager.default.removeItem(at: retomada(id))
        muda(id) {
            $0.nome = nome
            $0.caminho = "Documents/" + nome
            let c = Categoria(final: (nome as NSString).pathExtension)
            if c != .outro { $0.categoria = c }
            $0.bytes = tamanho
            $0.total = tamanho
        }
        conclui(id)
    }

    fileprivate func guardaLugar(_ id: UUID, _ local: URL) {
        guard let r = local.path.range(of: "/Library/") else { return }
        muda(id) { $0.caminho = "Library/" + local.path[r.upperBound...] }
        salva()
    }

    fileprivate func acabou(_ id: UUID, erro: Error?) {
        guard let item = item(id) else { return }
        guard let erro else {
            if item.hls && item.estado != .pronto {
                conclui(id)
                if let a = item.arquivo { Task { await mede(id, a) } }
            }
            return
        }
        // Pausado, apagado, pronto ou já recusado: o cancelamento é nosso
        guard item.estado == .baixando else { return }
        let e = erro as NSError
        let dados = e.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        guardaRetomada(dados, id)
        tarefas[id] = nil
        velocidade[id] = nil
        medida[id] = nil
        if e.userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] != nil {
            // O app foi fechado à força: volta para a fila sozinho
            muda(id) { $0.estado = .fila }
            andaFila()
            return salva()
        }
        falha(id, item.hls ? "Este vídeo não deixou baixar (\(e.localizedDescription))" : e.localizedDescription)
    }

    fileprivate func acabaramAvisos() {
        salva()
        avisaSistema?()
        avisaSistema = nil
    }

    private func conclui(_ id: UUID) {
        muda(id) { $0.estado = .pronto; $0.parte = 1; $0.erro = nil }
        if let i = item(id) { Abas.shared.atual.aviso = "Pronto: \(i.nome)" }
        solta(id)
    }

    private func falha(_ id: UUID, _ texto: String) {
        muda(id) { $0.estado = .falhou; $0.erro = texto }
        solta(id)
    }

    private func solta(_ id: UUID) {
        tarefas[id] = nil
        montagens[id] = nil
        interruptores[id] = nil
        velocidade[id] = nil
        medida[id] = nil
        andaFila()
        salva()
    }

    /// O vídeo HLS é uma pasta: soma o que tem dentro.
    private func mede(_ id: UUID, _ pasta: URL) async {
        let soma = await Task.detached { () -> Int64 in
            let lista = FileManager.default.enumerator(at: pasta, includingPropertiesForKeys: [.fileSizeKey])
            var s: Int64 = 0
            while let u = lista?.nextObject() as? URL { s += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            return s
        }.value
        muda(id) { $0.bytes = soma; $0.total = soma }
        salva()
    }

    // MARK: Miudezas

    func item(_ id: UUID) -> Item? { itens.first { $0.id == id } }

    private func muda(_ id: UUID, _ faz: (inout Item) -> Void) {
        guard let i = itens.firstIndex(where: { $0.id == id }) else { return }
        faz(&itens[i])
    }

    private func retomada(_ id: UUID) -> URL { Self.retomadas.appendingPathComponent(id.uuidString) }

    /// Sem dados de retomada (o servidor não aceita), o próximo começo é do zero.
    private func guardaRetomada(_ dados: Data?, _ id: UUID) {
        if let dados { try? dados.write(to: retomada(id), options: .atomic) } else { try? FileManager.default.removeItem(at: retomada(id)) }
    }

    /// Nada mais a baixar: os cookies emprestados do site não têm por que ficar.
    private func limpaCookies() {
        guard !itens.contains(where: { $0.andando || $0.estado == .falhou }) else { return }
        HTTPCookieStorage.shared.cookies?.forEach { HTTPCookieStorage.shared.deleteCookie($0) }
    }

    private func salva() {
        // Gravando ao vivo, a tela não pode apagar: o iPhone congelaria o app
        UIApplication.shared.isIdleTimerDisabled = GravacaoDaPagina.andando > 0 || itens.contains { $0.vivo == true && $0.estado == .baixando }
        ultimaGravacao = Date()
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(itens).write(to: Self.banco, options: .atomic)
        } catch { print("Não deu para guardar os downloads: \(error)") }
    }

    nonisolated static func id(_ t: URLSessionTask) -> UUID? { t.taskDescription.flatMap(UUID.init(uuidString:)) }

    /// Vídeo da internet com a origem que o site espera.
    static func video(_ url: URL, pagina: URL?, agente: String?) -> AVURLAsset {
        var cabecalhos: [String: String] = [:]
        if let pagina {
            cabecalhos["Referer"] = pagina.absoluteString
            // Transmissões costumam conferir também a origem, que o player do site manda sozinho
            if let e = pagina.scheme, let h = pagina.host { cabecalhos["Origin"] = "\(e)://\(h)" + (pagina.port.map { ":\($0)" } ?? "") }
        }
        if let agente { cabecalhos["User-Agent"] = agente }
        // A chave dos cabeçalhos não está na documentação da Apple; serve aqui porque o app é de uso próprio
        return AVURLAsset(url: url, options: [
            "AVURLAssetHTTPHeaderFieldsKey": cabecalhos,
            AVURLAssetHTTPCookiesKey: HTTPCookieStorage.shared.cookies(for: url) ?? [],
        ])
    }
}

private extension Task where Failure == Error {
    /// Se quem espera for cancelado, cancela o trabalho também.
    func comCancelamento() async throws -> Success {
        try await withTaskCancellationHandler { try await value } onCancel: { cancel() }
    }
}

/// Recebe os avisos do sistema (sempre na fila principal) e repassa ao gerenciador.
private final class Ouvinte: NSObject, URLSessionDownloadDelegate, AVAssetDownloadDelegate {
    private func passa(_ t: URLSessionTask, _ faz: @MainActor (Baixador, UUID) -> Void) {
        guard let id = Baixador.id(t) else { return }
        MainActor.assumeIsolated { faz(.shared, id) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        passa(downloadTask) { $0.andou($1, bytes: totalBytesWritten, total: totalBytesExpectedToWrite) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let resposta = downloadTask.response
        passa(downloadTask) { $0.chegou($1, em: location, resposta: resposta) }
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, willDownloadTo location: URL) {
        passa(assetDownloadTask) { $0.guardaLugar($1, location) }
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didFinishDownloadingTo location: URL) {
        passa(assetDownloadTask) { $0.guardaLugar($1, location) }
    }

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didLoad timeRange: CMTimeRange, totalTimeRangesLoaded loadedTimeRanges: [NSValue], timeRangeExpectedToLoad: CMTimeRange) {
        let feito = loadedTimeRanges.reduce(0.0) { $0 + $1.timeRangeValue.duration.seconds }
        let tudo = timeRangeExpectedToLoad.duration.seconds
        passa(assetDownloadTask) { $0.andou($1, parte: tudo > 0 ? feito / tudo : 0) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        passa(task) { $0.acabou($1, erro: error) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated { Baixador.shared.acabaramAvisos() }
    }
}
