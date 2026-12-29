import XCTest

/// Usa o app como uma pessoa: segura num vídeo, baixa, pausa, continua e confere a lista.
final class TestesTela: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        app.launchEnvironment["GARIMPO_ABRE"] = "http://127.0.0.1:8123/teste.html"
        app.launch()
        XCTAssertTrue(app.webViews.staticTexts["Texto comum"].waitForExistence(timeout: 40), "a página não abriu")
    }

    private func foto(_ nome: String) {
        let pasta = URL(fileURLWithPath: "/tmp/garimpo-fotos")
        try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: pasta.appendingPathComponent(nome + ".png"))
    }

    private func segura(_ y: CGFloat) {
        app.webViews.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 90, dy: y)).press(forDuration: 1.0)
    }

    func testSegurarNoVideoEBaixar() {
        foto("1-pagina")
        segura(100)
        XCTAssertTrue(app.buttons["Baixar"].waitForExistence(timeout: 5), "segurar no vídeo não abriu o menu")
        XCTAssertTrue(app.buttons["Copiar link real"].firstMatch.exists)
        foto("2-segurou-no-video")
        app.buttons["Baixar"].tap()

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Downloads'")).firstMatch.tap()
        let pausar = app.buttons["Pausar"]
        XCTAssertTrue(pausar.waitForExistence(timeout: 8), "o download não começou")
        sleep(2)
        foto("3-baixando")
        pausar.tap()
        XCTAssertTrue(app.buttons["Continuar"].waitForExistence(timeout: 5))
        sleep(1)
        foto("4-pausado")
        app.buttons["Continuar"].tap()
        XCTAssertTrue(app.staticTexts["Página de teste.mp4"].waitForExistence(timeout: 40))
        XCTAssertTrue(app.staticTexts["No iPhone"].waitForExistence(timeout: 40) || app.staticTexts["NO IPHONE"].exists, "o download não terminou")
        foto("5-pronto")
    }

    func testSegurarNaFotoNaoAbreOLink() {
        segura(300)
        XCTAssertTrue(app.buttons["Baixar imagem"].waitForExistence(timeout: 5), "segurar na foto não abriu o menu")
        foto("6-segurou-na-foto")
        app.buttons["Baixar imagem"].tap()
        sleep(2)
        XCTAssertFalse(app.webViews.staticTexts["ABRIU O LINK"].exists)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Downloads'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["foto.png"].waitForExistence(timeout: 20), "a foto não baixou")
        foto("7-foto-baixada")
        app.buttons["Pronto"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abas abertas'")).firstMatch.tap()
        sleep(1)
        foto("8-grade")
    }
}
