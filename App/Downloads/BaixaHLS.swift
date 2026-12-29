import Foundation
import Nucleo

/// Baixa os pedaços de um HLS e entrega um MP4. O que já desceu fica guardado: pausar ou fechar não perde nada.
struct BaixaHLS: Sendable {
    let item: Item
    let pasta: URL
    let avisa: @Sendable (_ parte: Double, _ bytes: Int64) -> Void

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
        let texto = try await leTexto(item.url)
        let q = ListaHLS.qualidades(texto, base: item.url)
        if !q.isEmpty {
            let escolhida = q.first { $0.banda == item.banda } ?? q[0]
            guard let u = escolhida.lista else { throw ErroDeMidia("A lista deste vídeo veio incompleta.") }
            lista = u
            som = escolhida.audio
        }
        let v = ListaHLS.pedacos(q.isEmpty ? texto : try await leTexto(lista), base: lista)
        var a: ListaDePedacos?
        if let som { a = ListaHLS.pedacos(try await leTexto(som), base: som) }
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

    private func pedido(_ u: URL) -> URLRequest {
        var r = URLRequest(url: u)
        if let a = item.agente { r.setValue(a, forHTTPHeaderField: "User-Agent") }
        if let p = item.pagina {
            r.setValue(p.absoluteString, forHTTPHeaderField: "Referer")
            if let e = p.scheme, let h = p.host { r.setValue("\(e)://\(h)" + (p.port.map { ":\($0)" } ?? ""), forHTTPHeaderField: "Origin") }
        }
        return r
    }

    private func leTexto(_ u: URL) async throws -> String {
        let (d, r) = try await Self.sessao.data(for: pedido(u))
        try confere(r)
        return String(decoding: d, as: UTF8.self)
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
