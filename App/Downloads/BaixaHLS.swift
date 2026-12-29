import Foundation
import Nucleo

/// Baixa os pedaços de um HLS e entrega um MP4. O que já desceu fica guardado: pausar ou fechar não perde nada.
struct BaixaHLS: Sendable {
    let item: Item
    let pasta: URL
    let avisa: @Sendable (_ parte: Double, _ bytes: Int64) -> Void
    /// Só na gravação ao vivo
    var gravou: @Sendable (_ segundos: Double, _ bytes: Int64) -> Void = { _, _ in }
    var parar: Interruptor?

    private static let sessao: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpCookieStorage = .shared
        c.urlCache = nil
        c.timeoutIntervalForRequest = 30
        c.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: c)
    }()

    func baixa() async throws -> URL {
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        var lista = item.url, som: URL?
        let (texto, base) = try await leTexto(item.url)
        let q = ListaHLS.qualidades(texto, base: base)
        if !q.isEmpty {
            let escolhida = q.first { $0.banda == item.banda } ?? q[0]
            guard let u = escolhida.lista else { throw ErroDeMidia("A lista deste vídeo veio incompleta.") }
            lista = u
            som = escolhida.audio
        }
        let (corpo, chegou) = q.isEmpty ? (texto, base) : try await leTexto(lista)
        let v = ListaHLS.pedacos(corpo, base: chegou)
        var a: ListaDePedacos?
        if let som {
            let (t, b) = try await leTexto(som)
            a = ListaHLS.pedacos(t, base: b)
        }
        for l in [v, a].compactMap({ $0 }) {
            if l.cifrada { throw ErroDeMidia("Este vídeo é criptografado. Baixe na opção “Dentro do Garimpo”.") }
            if !l.completa { throw ErroDeMidia("Este vídeo ainda está ao vivo.") }
        }
        guard !v.pedacos.isEmpty else { throw ErroDeMidia("Não achei os pedaços deste vídeo.") }

        let sv = v.pedacos.enumerated().map { ($0.element, pasta.appendingPathComponent("v\($0.offset)")) }
        let sa = (a?.pedacos ?? []).enumerated().map { ($0.element, pasta.appendingPathComponent("a\($0.offset)")) }
        try await baixaTodos(sv + sa)
        return try await MontadorMP4.monta(
            video: sv.map { ($0.1, $0.0.quebra) }, videoFmp4: v.fmp4,
            audio: sa.map { ($0.1, $0.0.quebra) }, audioFmp4: a?.fmp4 ?? false, em: pasta)
    }

    // MARK: Gravar ao vivo

    private struct Gravado: Codable { var nome: String; var som: Bool; var quebra: Bool; var fmp4: Bool; var segundos: Double; var bytes: Int64 }
    private struct Trilha { var url: URL; var som: Bool; var ultima: Int?; var inicio: Pedaco?; var falhou = false }

    /// Acompanha a transmissão e guarda cada pedaço novo. Termina quando mandam parar ou a live acaba.
    func grava() async throws -> URL {
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        let caderno = pasta.appendingPathComponent("gravado.json")
        // Já tinha começado antes (app fechado, pausa): continua no mesmo arquivo, com uma emenda
        var feitos = (try? JSONDecoder().decode([Gravado].self, from: Data(contentsOf: caderno))) ?? []
        let retomou = !feitos.isEmpty
        var trilhas: [Trilha] = []
        var espera = 2.0, sumiu: Date?

        func abre() async throws {
            let (texto, base) = try await leTexto(item.url)
            let q = ListaHLS.qualidades(texto, base: base)
            let escolhida = q.first { $0.banda == item.banda } ?? q.first
            let novas = [(escolhida?.lista ?? item.url, false)] + (escolhida?.audio.map { [($0, true)] } ?? [])
            trilhas = novas.map { n in
                let velha = trilhas.first { $0.som == n.1 }
                return Trilha(url: n.0, som: n.1, ultima: velha?.ultima, inicio: velha?.inicio, falhou: velha != nil || retomou)
            }
        }

        func umaVolta() async throws -> Bool {
            var acabou = false
            for i in trilhas.indices {
                let (texto, base) = try await leTexto(trilhas[i].url)
                let l = ListaHLS.pedacos(texto, base: base)
                if l.cifrada { throw ErroDeMidia("Esta transmissão é criptografada e não dá para gravar.") }
                espera = min(max(l.alvo / 2, 1), 4)
                acabou = acabou || l.completa
                let midias = l.pedacos.filter { $0.duracao > 0 }
                let numerados = midias.enumerated().map { (l.sequencia + $0.offset, $0.element) }
                // O servidor recomeçou a contagem
                if let u = trilhas[i].ultima, let fim = numerados.last?.0, fim < u - 5 { trilhas[i].ultima = nil; trilhas[i].falhou = true }
                // No começo pega só o que está passando agora, não as horas que já foram
                let novos = trilhas[i].ultima.map { u in numerados.filter { $0.0 > u } } ?? Array(numerados.suffix(3))
                for (n, p) in novos {
                    if parar?.ligado ?? false { return true }
                    if let u = trilhas[i].ultima, n > u + 1 { trilhas[i].falhou = true }
                    if l.fmp4, let ini = l.inicio(de: p), ini != trilhas[i].inicio {
                        try await guarda(ini, som: trilhas[i].som, quebra: false, fmp4: true, &feitos)
                        trilhas[i].inicio = ini
                    }
                    do {
                        try await guarda(p, som: trilhas[i].som, quebra: p.quebra || trilhas[i].falhou, fmp4: l.fmp4, &feitos)
                        trilhas[i].falhou = false
                    } catch {
                        try Task.checkCancellation()
                        trilhas[i].falhou = true
                    }
                    trilhas[i].ultima = n
                    let v = feitos.filter { !$0.som }
                    gravou(v.reduce(0) { $0 + $1.segundos }, feitos.reduce(0) { $0 + $1.bytes })
                }
                try JSONEncoder().encode(feitos).write(to: caderno, options: .atomic)
            }
            return acabou
        }

        while !(parar?.ligado ?? false) {
            try Task.checkCancellation()
            do {
                if trilhas.isEmpty || sumiu != nil { try await abre() }
                let acabou = try await umaVolta()
                sumiu = nil
                if acabou { break }
            } catch {
                try Task.checkCancellation()
                if feitos.isEmpty { throw error }
                if let e = error as? ErroDeMidia, e.criptografia { throw e }
                // Sem sinal por um minuto: a live acabou. Salva o que tem
                if let s = sumiu { if Date().timeIntervalSince(s) > 60 { break } } else { sumiu = Date() }
            }
            let livre = (try? pasta.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? .max
            // A montagem precisa de espaço para mais uma cópia
            if livre < feitos.reduce(Int64(0)) { $0 + $1.bytes } * 2 + 300_000_000 { break }
            let ate = Date().addingTimeInterval(espera)
            while Date() < ate, !(parar?.ligado ?? false) { try await Task.sleep(for: .milliseconds(250)) }
        }
        let video = feitos.filter { !$0.som }, som = feitos.filter(\.som)
        guard !video.isEmpty else { throw ErroDeMidia("A gravação parou antes de chegar algum pedaço.") }
        avisa(0.98, feitos.reduce(0) { $0 + $1.bytes })
        return try await MontadorMP4.monta(
            video: video.map { (pasta.appendingPathComponent($0.nome), $0.quebra) }, videoFmp4: video[0].fmp4,
            audio: som.map { (pasta.appendingPathComponent($0.nome), $0.quebra) }, audioFmp4: som.first?.fmp4 ?? false, em: pasta)
    }

    private func guarda(_ p: Pedaco, som: Bool, quebra: Bool, fmp4: Bool, _ feitos: inout [Gravado]) async throws {
        let nome = "g\(feitos.count)"
        let n = try await baixaUm(p, pasta.appendingPathComponent(nome))
        feitos.append(Gravado(nome: nome, som: som, quebra: quebra, fmp4: fmp4, segundos: p.duracao, bytes: n))
    }

    private func pedido(_ u: URL) -> URLRequest {
        var r = URLRequest(url: u)
        if let a = item.agente { r.setValue(a, forHTTPHeaderField: "User-Agent") }
        if let p = item.pagina {
            r.setValue(p.absoluteString, forHTTPHeaderField: "Referer")
            if let e = p.scheme, let h = p.host { r.setValue("\(e)://\(h)" + (p.port.map { ":\($0)" } ?? ""), forHTTPHeaderField: "Origin") }
        }
        return r
    }

    /// O texto e o endereço onde ele estava: se o servidor redirecionou, os pedaços partem de lá.
    private func leTexto(_ u: URL) async throws -> (String, URL) {
        let (d, r) = try await Self.sessao.data(for: pedido(u))
        try confere(r)
        return (String(decoding: d, as: UTF8.self), r.url ?? u)
    }

    private func confere(_ r: URLResponse) throws {
        guard let c = (r as? HTTPURLResponse)?.statusCode, !(200..<300).contains(c) else { return }
        throw ErroDeMidia([401, 403, 410].contains(c) ? "O site recusou (\(c)). O link pode ter vencido: abra a página de novo." : "O site respondeu com erro \(c).")
    }

    private func baixaTodos(_ todos: [(Pedaco, URL)]) async throws {
        func tamanho(_ u: URL) -> Int64 { (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? NSNumber)?.int64Value ?? 0 }
        let feitos = todos.filter { tamanho($0.1) > 0 }
        var bytes = feitos.reduce(Int64(0)) { $0 + tamanho($1.1) }
        var faltam = todos.filter { tamanho($0.1) == 0 }[...]
        var prontos = feitos.count
        avisa(Double(prontos) / Double(todos.count) * 0.97, bytes)
        try await withThrowingTaskGroup(of: Int64.self) { grupo in
            func proximo() {
                guard let (p, destino) = faltam.popFirst() else { return }
                grupo.addTask { try await self.baixaUm(p, destino) }
            }
            for _ in 0..<5 { proximo() }
            while let n = try await grupo.next() {
                bytes += n
                prontos += 1
                // Os últimos 3% são a montagem do MP4
                avisa(Double(prontos) / Double(todos.count) * 0.97, bytes)
                proximo()
            }
        }
    }

    private func baixaUm(_ p: Pedaco, _ destino: URL) async throws -> Int64 {
        var r = pedido(p.url)
        if let c = p.comeco, let t = p.tamanho { r.setValue("bytes=\(c)-\(c + t - 1)", forHTTPHeaderField: "Range") }
        var tentativa = 0
        while true {
            do {
                let (dados, resposta) = try await Self.sessao.data(for: r)
                try confere(resposta)
                var util = dados
                // Servidor que ignora o pedido de parte manda o arquivo inteiro
                if let c = p.comeco, let t = p.tamanho, dados.count > t, dados.count >= c + t { util = dados.subdata(in: c..<(c + t)) }
                try util.write(to: destino, options: .atomic)
                return Int64(util.count)
            } catch let e as ErroDeMidia {
                throw e
            } catch {
                tentativa += 1
                if tentativa > 3 || Task.isCancelled { throw error }
                try await Task.sleep(for: .seconds(tentativa))
            }
        }
    }
}

/// Avisa a gravação, que roda em outra linha, que é hora de parar e salvar.
final class Interruptor: @unchecked Sendable {
    private let trava = NSLock()
    private var valor = false
    var ligado: Bool { trava.withLock { valor } }
    func liga() { trava.withLock { valor = true } }
}

private extension ListaDePedacos {
    /// Cabeçalho que vale para este pedaço: o último antes dele.
    func inicio(de p: Pedaco) -> Pedaco? {
        guard let i = pedacos.firstIndex(of: p) else { return nil }
        return pedacos[..<i].last { $0.duracao == 0 }
    }
}
