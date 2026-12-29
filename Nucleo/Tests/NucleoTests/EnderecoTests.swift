import XCTest
@testable import Nucleo

final class EnderecoTests: XCTestCase {
    private func resolve(_ t: String, _ b: Buscador = .google) -> String? {
        Endereco.resolve(t, buscador: b)?.absoluteString
    }

    func testSites() {
        XCTAssertEqual(resolve("exemplo.com"), "https://exemplo.com")
        XCTAssertEqual(resolve("  g1.globo.com/economia?x=1 "), "https://g1.globo.com/economia?x=1")
        XCTAssertEqual(resolve("http://exemplo.com"), "http://exemplo.com")
        XCTAssertEqual(resolve("exemplo.com:8080/a"), "https://exemplo.com:8080/a")
        XCTAssertEqual(resolve("192.168.0.1"), "http://192.168.0.1")
        XCTAssertEqual(resolve("localhost:3000"), "http://localhost:3000")
    }

    func testBuscas() {
        for termo in ["gatos", "3.14", "fulano@exemplo.com", "javascript:alert(1)", "o que é swift.org", "999.1.1.1", "a..com", "exemplo.com:99999"] {
            XCTAssertTrue(resolve(termo)?.hasPrefix("https://www.google.com/search?q=") ?? false, termo)
        }
        XCTAssertEqual(resolve("c++ & java", .duckduckgo), "https://duckduckgo.com/?q=c%2B%2B%20%26%20java")
        XCTAssertNil(resolve("   "))
    }

    func testSiteCurto() {
        XCTAssertEqual(Endereco.siteCurto(URL(string: "https://www.exemplo.com/abc")), "exemplo.com")
        XCTAssertEqual(Endereco.siteCurto(nil), "")
    }
}
