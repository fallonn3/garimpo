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
