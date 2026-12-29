import XCTest
@testable import Nucleo

final class FiltrosTests: XCTestCase {
    private func casa(_ filtro: String, _ url: String) -> Bool {
        let r = try! NSRegularExpression(pattern: Filtros.regex(filtro)!, options: .caseInsensitive)
        return r.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
    }

    func testPadroes() {
        XCTAssertTrue(casa("||ads.com^", "https://x.ads.com/a.js"))
        XCTAssertTrue(casa("||ads.com^", "https://ads.com/"))
        XCTAssertFalse(casa("||ads.com^", "https://meusads.com/"))
        XCTAssertFalse(casa("||ads.com^", "https://ads.com.br/"))
        XCTAssertTrue(casa("/banner/*/img?x=", "https://a.com/banner/9/img?x=1"))
        XCTAssertNil(Filtros.regex("/^regex$/"))
        XCTAssertNil(Filtros.regex("^"))
    }

    func testConverte() throws {
        let (b, l) = Filtros.converte("""
        [Adblock Plus 2.0]
        ! comentário
        ||ads.com^$third-party,script
        ||y.com^$domain=a.com|~b.com
        ||z.com^$domain=~b.com,~image
        ||w.com^$redirect=noop
        @@||ads.com/ok.js$script
        /hit$ping
        ##.anuncio
        a.com,b.com##.topo
        b.com#@#.topo
        ##div:has-text(oi)
        a.com##+js(x)
        """)
        XCTAssertEqual(b.count, 5)
        XCTAssertEqual(b[0].trigger.carga, ["third-party"])
        XCTAssertEqual(b[0].trigger.tipos, ["script"])
        XCTAssertEqual(b[1].trigger.menosEm, ["*b.com"])
        XCTAssertFalse(b[1].trigger.tipos!.contains("image") || b[1].trigger.tipos!.contains("document"))
        XCTAssertEqual(b[2].trigger.tipos, ["ping"], "não pode barrar as chamadas comuns do site")
        XCTAssertEqual(b[3].action.selector, ".anuncio")
        XCTAssertEqual(b[4].trigger.soEm, ["*a.com"])
        XCTAssertEqual(l.count, 1)
        let json = String(decoding: try JSONEncoder().encode(b[0]), as: UTF8.self)
        XCTAssertTrue(json.contains("\"url-filter\"") && json.contains("\"load-type\""))
        XCTAssertEqual(Filtros.blocos(b, libera: l, tamanho: 3).map(\.count), [4, 3])
    }

    func testLegendas() {
        let l = Legendas.le("1\r\n00:00:01,500 --> 00:00:03,000\r\n<i>Olá</i>\r\nmundo\r\n\r\n2\r\n01:00:00,000 --> 01:00:01,000\r\nFim\r\n")
        XCTAssertEqual(l, [Legenda(de: 1.5, ate: 3, texto: "Olá\nmundo"), Legenda(de: 3600, ate: 3601, texto: "Fim")])
        XCTAssertEqual(Legendas.le("WEBVTT\n\n00:01.000 --> 00:02.000 line:0\nOi &amp; tchau").first?.texto, "Oi & tchau")
        XCTAssertEqual(Legendas.agora(l, 2), "Olá\nmundo")
        XCTAssertEqual(Legendas.agora(l, 5), "")
    }
}
