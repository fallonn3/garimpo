import XCTest
@testable import Nucleo

final class DownloadTests: XCTestCase {
    private func nome(_ t: String, _ s: String?, _ u: String, _ m: String? = nil) -> String {
        NomeDeArquivo.monta(titulo: t, sugerido: s, url: URL(string: u)!, mime: m)
    }

    func testNomes() {
        XCTAssertEqual(nome("Meu vídeo: parte 1/2", "x8f3.mp4", "https://a.com/x8f3.mp4"), "Meu vídeo parte 1 2.mp4")
        XCTAssertEqual(nome("", "relatorio.pdf", "https://a.com/baixar?id=3"), "relatorio.pdf")
        XCTAssertEqual(nome("", nil, "https://a.com/foto", "image/jpeg"), "foto.jpg")
        XCTAssertEqual(nome("", nil, "https://a.com/", nil), "Arquivo")
        XCTAssertFalse(nome("../../etc", nil, "https://a.com/v.mp4").contains("/"))
        XCTAssertLessThanOrEqual(nome(String(repeating: "a", count: 500), nil, "https://a.com/v.mp4").count, 94)
    }

    func testNomeLivre() {
        let ja: Set = ["a.mp4", "a (2).mp4"]
        XCTAssertEqual(NomeDeArquivo.livre("a.mp4") { ja.contains($0) }, "a (3).mp4")
        XCTAssertEqual(NomeDeArquivo.livre("b.mp4") { ja.contains($0) }, "b.mp4")
    }

    func testQualidades() {
        let q = ListaHLS.qualidades("""
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,CODECS="avc1.4d401e,mp4a.40.2"
        360.m3u8
        #EXT-X-STREAM-INF:CODECS="avc1,mp4a",BANDWIDTH=5000000,AVERAGE-BANDWIDTH=4000000,RESOLUTION=1920x1080
        1080.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=3000000,RESOLUTION=1920x1080
        1080b.m3u8
        #EXT-X-STREAM-INF:PROGRAM-ID=1
        ruim.m3u8
        """)
        XCTAssertEqual(q.map(\.nome), ["1080p", "360p"])
        XCTAssertEqual(q[0].banda, 5_000_000)
        XCTAssertEqual(q[1].bytes(duracao: 10), 1_000_000)
        XCTAssertEqual(ListaHLS.qualidades("#EXTM3U\r\n#EXT-X-STREAM-INF:BANDWIDTH=64000\r\na\r\n").first?.nome, "64 kbps")
    }

    func testToque() {
        XCTAssertNil(Toque(mensagem: ["link": "javascript:alert(1)"]))
        let t = Toque(mensagem: ["temVideo": true, "video": "", "imagem": "https://a.com/i.jpg"])
        XCTAssertEqual(t?.temVideo, true)
        XCTAssertNil(t?.video)
        XCTAssertEqual(t?.imagem?.host, "a.com")
    }
}
