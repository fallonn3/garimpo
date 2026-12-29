import XCTest
@testable import Nucleo

final class MidiaTests: XCTestCase {
    private func midia(_ url: String, _ tipo: String, _ mais: [String: Any] = [:]) -> Midia? {
        Midia(mensagem: mais.merging(["url": url, "tipo": tipo]) { a, _ in a })
    }

    func testRecusaMensagemForjada() {
        XCTAssertNil(midia("javascript:alert(1)", "video"))
        XCTAssertNil(midia("file:///etc/passwd", "video"))
        XCTAssertNil(midia("https://a.com/v.mp4", "qualquer"))
        XCTAssertNil(midia("https://a.com/" + String(repeating: "x", count: 9000), "video"))
        XCTAssertNil(Midia(mensagem: [:]))
        let m = midia("https://a.com/v.mp4", "video", ["duracao": Double.infinity, "largura": -5.0, "pagina": "file:///x"])
        XCTAssertEqual(m?.duracao, 0)
        XCTAssertEqual(m?.largura, 0)
        XCTAssertNil(m?.pagina)
    }

    func testJuntaSemRepetirECompleta() throws {
        var a = Achados()
        XCTAssertTrue(a.vazio)
        a.junta(try XCTUnwrap(midia("https://a.com/v.mp4", "video")))
        a.junta(try XCTUnwrap(midia("https://a.com/v.mp4", "video", ["duracao": 185.0, "largura": 1920.0, "altura": 1080.0])))
        XCTAssertEqual(a.midias.count, 1)
        XCTAssertEqual(a.midias[0].detalhes, "1920×1080 · 3:05")
    }

    func testOrdem() throws {
        var a = Achados()
        a.junta(try XCTUnwrap(midia("https://a.com/som.mp3", "audio")))
        a.junta(try XCTUnwrap(midia("https://a.com/720.m3u8", "hls")))
        a.junta(try XCTUnwrap(midia("https://a.com/v.mp4", "video")))
        a.junta(try XCTUnwrap(midia("https://a.com/tudo.m3u8", "hls", ["principal": true])))
        a.junta(try XCTUnwrap(midia("https://a.com/drm.mpd", "dash", ["protegida": true, "principal": true])))
        XCTAssertEqual(a.midias.map(\.url.lastPathComponent), ["tudo.m3u8", "v.mp4", "720.m3u8", "som.mp3", "drm.mpd"])
        XCTAssertTrue(a.temProtecao)
    }

    func testQualidadesViramUmaSo() throws {
        // A qualidade pode ser vista antes ou depois da lista principal
        for antes in [true, false] {
            var a = Achados()
            let mestre = try XCTUnwrap(midia("https://a.com/m?t=1", "hls", ["principal": true, "filhas": ["https://a.com/720", "https://a.com/480"]]))
            let filha = try XCTUnwrap(midia("https://a.com/720", "hls", ["aoVivo": true]))
            for m in antes ? [filha, mestre] : [mestre, filha] { a.junta(m) }
            XCTAssertEqual(a.midias.map(\.id), ["https://a.com/m?t=1"])
            XCTAssertTrue(a.midias[0].aoVivo)
            XCTAssertEqual(a.acha(URL(string: "https://a.com/720"))?.id, "https://a.com/m?t=1")
        }
    }

    func testQualidadeComEnderecoAcrescentado() throws {
        for antes in [true, false] {
            var a = Achados()
            let mestre = try XCTUnwrap(midia("https://a.com/m_auto.m3u8?k=1", "hls", ["principal": true, "filhas": ["https://b.com/480.m3u8?t=baixa&c=h264"]]))
            let filha = try XCTUnwrap(midia("https://b.com/480.m3u8?t=baixa&c=h264&extra=v2&k=9", "hls", ["aoVivo": true]))
            for m in antes ? [filha, mestre] : [mestre, filha] { a.junta(m) }
            XCTAssertEqual(a.midias.map(\.id), ["https://a.com/m_auto.m3u8?k=1"])
            XCTAssertEqual(a.para(video: nil, lista: filha.url).first?.id, "https://a.com/m_auto.m3u8?k=1")
        }
        // Mesmo caminho com outro número é outro vídeo
        XCTAssertFalse(Achados.mesma(filha: "https://a.com/v.m3u8?id=1", pedida: "https://a.com/v.m3u8?id=2"))
    }

    func testListaDeFachada() throws {
        let u = try XCTUnwrap(URL(string: "https://a.com/x.m3u8"))
        XCTAssertTrue(ListaHLS.fachada("#EXTM3U\n#EXTINF:2,\nmedia.mp4\n#EXTINF:2,\nmedia.mp4\n", base: u, aoVivo: true))
        XCTAssertTrue(ListaHLS.fachada("#EXTM3U\n#EXTINF:12,\nanuncio.m4s\n#EXT-X-ENDLIST\n", base: u, aoVivo: true))
        XCTAssertFalse(ListaHLS.fachada("#EXTM3U\n#EXTINF:2,\n1.mp4\n#EXTINF:2,\n2.mp4\n", base: u, aoVivo: true))
        // Um arquivo só, dividido em faixas, é normal
        XCTAssertFalse(ListaHLS.fachada("#EXTM3U\n#EXTINF:2,\n#EXT-X-BYTERANGE:9@0\nt.mp4\n#EXTINF:2,\n#EXT-X-BYTERANGE:9@9\nt.mp4\n#EXT-X-ENDLIST", base: u, aoVivo: false))
    }

    func testVideoDeCarregandoNaoEhOLink() throws {
        let espera = URL(string: "https://a.com/preloader.mp4"), vivo = URL(string: "https://a.com/vivo.m3u8")
        var a = Achados()
        a.junta(try XCTUnwrap(midia("https://a.com/preloader.mp4", "video", ["espera": true])))
        XCTAssertTrue(a.principais.isEmpty)
        XCTAssertEqual(a.resto.count, 1)
        XCTAssertTrue(a.para(video: espera, lista: nil).isEmpty)
        // A transmissão apareceu, mesmo que em outro quadro da página
        a.junta(try XCTUnwrap(midia("https://a.com/vivo.m3u8", "hls", ["aoVivo": true])))
        XCTAssertEqual(a.para(video: espera, lista: nil).map(\.url), [vivo])
        // Transmissão sem link: não oferece outro vídeo no lugar
        var d = Achados()
        d.direta = true
        d.junta(try XCTUnwrap(midia("https://a.com/propaganda.mp4", "video", ["duracao": 60.0])))
        XCTAssertTrue(d.para(video: nil, lista: nil).isEmpty)
        XCTAssertEqual(d.para(video: URL(string: "https://a.com/propaganda.mp4"), lista: nil).count, 1)
    }

    func testLinkDisfarcadoViraTransmissao() throws {
        var a = Achados()
        a.junta(try XCTUnwrap(midia("https://a.com/leva", "video", [:])))
        a.junta(try XCTUnwrap(midia("https://a.com/leva", "hls", ["aoVivo": true])))
        XCTAssertEqual(a.midias.map(\.tipo), [.hls])
        a.junta(try XCTUnwrap(midia("https://a.com/leva", "video", [:])))
        XCTAssertEqual(a.midias.map(\.tipo), [.hls])
    }

    func testToqueNaLive() throws {
        var a = Achados()
        a.junta(try XCTUnwrap(midia("https://a.com/preto.mp4", "video", ["duracao": 3.0])))
        a.junta(try XCTUnwrap(midia("https://a.com/pedaco.mp4", "video", ["buscada": true])))
        a.junta(try XCTUnwrap(midia("https://a.com/vivo.m3u8", "hls", ["aoVivo": true])))
        let preto = URL(string: "https://a.com/preto.mp4"), vivo = URL(string: "https://a.com/vivo.m3u8")
        XCTAssertEqual(a.para(video: preto, lista: vivo).first?.url, vivo)
        XCTAssertEqual(a.para(video: nil, lista: vivo).map(\.url), [vivo])
        XCTAssertEqual(a.para(video: nil, lista: nil).map(\.url), [vivo])
        XCTAssertEqual(a.principais.map(\.url), [vivo])
        XCTAssertEqual(a.resto.count, 2)
        // Vídeo comum continua sendo ele mesmo
        a.junta(try XCTUnwrap(midia("https://a.com/filme.mp4", "video", ["duracao": 900.0])))
        XCTAssertEqual(a.para(video: URL(string: "https://a.com/filme.mp4"), lista: nil).map(\.url.lastPathComponent), ["filme.mp4"])
        // Só um clipe curto na página: ele é o principal
        var b = Achados()
        b.junta(try XCTUnwrap(midia("https://a.com/preto.mp4", "video", ["duracao": 3.0])))
        XCTAssertEqual(b.principais.count, 1)
        b.confirma("https://a.com/preto.mp4", aoVivo: false, largura: 640, altura: 360, duracao: 3)
        XCTAssertEqual(b.midias[0].detalhes, "640×360 · 0:03")
    }

    func testVersoesDaFoto() {
        func p(_ t: String) -> [String] { Foto.palpites(URL(string: t)!).map(\.absoluteString) }
        XCTAssertEqual(p("https://pbs.twimg.com/media/A?format=jpg&name=small"), ["https://pbs.twimg.com/media/A?format=jpg&name=orig"])
        XCTAssertEqual(p("https://i.pinimg.com/236x/a/b.jpg"), ["https://i.pinimg.com/originals/a/b.jpg"])
        XCTAssertEqual(p("https://upload.wikimedia.org/w/thumb/a/ab/F.jpg/300px-F.jpg"), ["https://upload.wikimedia.org/w/a/ab/F.jpg"])
        XCTAssertEqual(p("https://lh3.googleusercontent.com/abc=w200-h100"), ["https://lh3.googleusercontent.com/abc=s0"])
        XCTAssertEqual(p("https://a.com/foto-300x200.jpg"), ["https://a.com/foto.jpg"])
        XCTAssertEqual(p("https://a.com/f.jpg?w=300&id=9"), ["https://a.com/f.jpg?id=9"])
        XCTAssertEqual(p("https://a.com/f.jpg?id=9"), [])
        XCTAssertNil(Foto(mensagem: ["urls": ["javascript:x", "file:///a"]], pagina: nil))
        XCTAssertEqual(Foto(mensagem: ["urls": ["https://a.com/f.jpg?w=3"], "largura": 5], pagina: nil)?.tentativas.count, 2)
    }

    func testToqueDaMira() {
        XCTAssertNil(Toque(mensagem: ["temVideo": false]))
        let t = Toque(mensagem: ["mira": true, "quadro": [0, 10.5, 300, 100], "dados": "data:image/png;base64,AA=="])
        XCTAssertEqual(t?.quadro, [0, 10.5, 300, 100])
        XCTAssertNotNil(t?.dados)
        XCTAssertNil(Toque(mensagem: ["mira": true, "dados": "data:text/html,x", "quadro": [1, 2]])?.dados)
    }

    func testLimite() throws {
        var a = Achados()
        for i in 0..<400 { a.junta(try XCTUnwrap(midia("https://a.com/\(i).mp4", "video"))) }
        XCTAssertEqual(a.midias.count, Achados.limite)
    }

    func testTempo() {
        XCTAssertEqual(Midia.tempo(5), "0:05")
        XCTAssertEqual(Midia.tempo(3725), "1:02:05")
    }
}
