import XCTest
@testable import Nucleo

final class HLSTests: XCTestCase {
    private let base = URL(string: "https://a.com/v/mestre.m3u8?t=1")!

    func testEnderecosESomSeparado() {
        let q = ListaHLS.qualidades("""
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="s",NAME="en",DEFAULT=NO,URI="en.m3u8"
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="s",NAME="pt",DEFAULT=YES,URI="pt.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=9,RESOLUTION=2x2,AUDIO="s"
        #EXT-X-COMENTARIO

        /x/1080.m3u8
        """, base: base)
        XCTAssertEqual(q.first?.lista?.absoluteString, "https://a.com/x/1080.m3u8")
        XCTAssertEqual(q.first?.audio?.absoluteString, "https://a.com/v/pt.m3u8")
    }

    func testPedacos() {
        let p = ListaHLS.pedacos("""
        #EXTM3U
        #EXT-X-MAP:URI="i.mp4",BYTERANGE="100@0"
        #EXTINF:4.5,
        #EXT-X-BYTERANGE:50@100
        t.mp4
        #EXTINF:3,
        #EXT-X-BYTERANGE:60
        t.mp4
        #EXT-X-DISCONTINUITY
        #EXTINF:2,
        https://b.com/z.m4s
        #EXT-X-ENDLIST
        """, base: base)
        XCTAssertEqual(p.pedacos.map(\.comeco), [0, 100, 150, nil])
        XCTAssertEqual(p.pedacos.map(\.tamanho), [100, 50, 60, nil])
        XCTAssertEqual(p.pedacos.map(\.quebra), [false, false, false, true])
        XCTAssertEqual(p.duracao, 9.5)
        XCTAssertTrue(p.completa && p.fmp4 && !p.cifrada)
        XCTAssertTrue(ListaHLS.pedacos("#EXT-X-KEY:METHOD=AES-128,URI=\"k\"\n#EXTINF:1,\na.ts", base: base).cifrada)
    }

    /// Vídeo de verdade, feito pelo ffmpeg no GitHub (5 s, 30 quadros por segundo, som de 44,1 kHz).
    func testLeTSDeVerdade() throws {
        guard let pasta = ProcessInfo.processInfo.environment["GARIMPO_HLS"] else { throw XCTSkip("sem ffmpeg") }
        let dir = URL(fileURLWithPath: pasta)
        let lista = ListaHLS.pedacos(try String(contentsOf: dir.appendingPathComponent("ts.m3u8"), encoding: .utf8), base: dir)
        XCTAssertGreaterThan(lista.pedacos.count, 1)
        let l = LeitorTS()
        for p in lista.pedacos { l.le(try Data(contentsOf: dir.appendingPathComponent(p.url.lastPathComponent))) }
        XCTAssertEqual(l.video.count, 150)
        XCTAssertEqual(l.taxa, 44100)
        XCTAssertEqual(l.canais, 2)
        XCTAssertEqual(l.audio.count, 5 * 44100 / 1024, accuracy: 4)
        XCTAssertTrue(l.video[0].chave)
        XCTAssertFalse(l.estranho)
        XCTAssertEqual(l.video.map(\.dts), l.video.map(\.dts).sorted())
        let ptsOrdenado = l.video.map(\.pts).sorted()
        XCTAssertEqual(Double(ptsOrdenado.last! - ptsOrdenado[0]) / 90000, 149.0 / 30, accuracy: 0.05)
    }
}
