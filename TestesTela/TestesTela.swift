import XCTest

/// Usa o app como uma pessoa faria e tira fotos das telas.
final class TestesTela: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() { continueAfterFailure = false }

    /// Falhou: guarda como a tela estava, para dar para ver o motivo.
    override func record(_ issue: XCTIssue) {
        foto("falhou-" + name.filter(\.isLetter))
        try? app.debugDescription.write(toFile: "/tmp/garimpo-fotos/falhou-" + name.filter(\.isLetter) + ".txt", atomically: true, encoding: .utf8)
        super.record(issue)
    }

    private func abre(_ pagina: String) {
        app.launchEnvironment["GARIMPO_ABRE"] = "http://127.0.0.1:8123/" + pagina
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

    private func toca(_ nome: String, _ erro: String = "") {
        let b = app.buttons[nome].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "não achei o botão \(nome) \(erro)")
        b.tap()
    }

    /// Espera a animação do menu acabar antes de escolher.
    private func menu() {
        toca("Mais opções")
        sleep(1)
    }

    /// Primeira vez do Face ID: o iPhone pergunta se o app pode usar.
    private func permiteFaceID() {
        let s = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if s.alerts.firstMatch.waitForExistence(timeout: 6) { s.alerts.buttons.element(boundBy: s.alerts.buttons.count - 1).tap() }
    }

    /// Os botões do player somem sozinhos: se já sumiram, um toque traz de volta.
    private func fechaPlayer() {
        let x = app.buttons["Fechar o player"]
        for _ in 0..<3 {
            if !x.exists { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.3)).tap() }
            if x.waitForExistence(timeout: 3) { return x.tap() }
        }
        XCTFail("os botões do player não voltaram")
    }

    private func downloads() { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Downloads'")).firstMatch.tap() }

    private func linha(_ texto: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", texto)).firstMatch
    }

    func test1SegurarNoVideoEBaixar() {
        abre("teste.html")
        foto("01-pagina")
        segura(100)
        XCTAssertTrue(app.buttons["Copiar link real"].firstMatch.waitForExistence(timeout: 5), "segurar no vídeo não abriu o menu")
        foto("02-segurou-no-video")
        toca("Baixar")
        sleep(1)
        downloads()
        XCTAssertTrue(app.buttons["Pausar"].waitForExistence(timeout: 8), "o download não começou")
        foto("03-baixando")
        app.buttons["Pausar"].tap()
        toca("Continuar")
        XCTAssertTrue(app.staticTexts["Em andamento"].waitForNonExistence(timeout: 40), "o download não terminou")
        XCTAssertTrue(linha("Página de teste.mp4").exists)
        foto("04-pronto")
    }

    func test2SegurarNaFoto() {
        abre("teste.html")
        segura(300)
        toca("Baixar imagem")
        sleep(2)
        XCTAssertFalse(app.webViews.staticTexts["ABRIU O LINK"].exists)
        downloads()
        XCTAssertTrue(linha("foto.png").waitForExistence(timeout: 20), "a foto não baixou")
        foto("05-biblioteca")
        toca("Pronto")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abas abertas'")).firstMatch.tap()
        sleep(1)
        foto("06-grade")
    }

    private func hls(_ qual: String) {
        abre("hls.html?" + qual)
        segura(110)
        toca("Baixar")
        toca("Melhor qualidade")
        sleep(1)
        downloads()
        let nome = "HLS \(qual).mp4"
        XCTAssertTrue(linha(nome).waitForExistence(timeout: 10))
        let acabou = app.staticTexts["Em andamento"].waitForNonExistence(timeout: 40)
        foto("07-hls-\(qual)")
        XCTAssertTrue(acabou, "não virou MP4: " + app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | "))
        linha(nome).tap()
        XCTAssertTrue(app.buttons["Fechar o player"].waitForExistence(timeout: 10), "o player não abriu")
        XCTAssertTrue(app.staticTexts["0:05"].firstMatch.waitForExistence(timeout: 10), "o vídeo não tocou")
        foto("08-player-\(qual)")
        XCTAssertFalse(app.staticTexts["Não deu para tocar"].exists)
        fechaPlayer()
    }

    func test3HLSemTS() { hls("ts") }
    func test4HLSemFMP4() { hls("fmp4") }
    func test5HLScomSomSeparado() { hls("separado") }

    func test9LiveNaPagina() {
        abre("live.html")
        XCTAssertTrue(app.webViews.staticTexts["AO VIVO ANDANDO"].waitForExistence(timeout: 40), "a live não andou na página")
        foto("20-live-na-pagina")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mídias da página'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Assistir"].waitForExistence(timeout: 20), "não reconheceu o ao vivo")
        sleep(6)
        foto("21-midias-com-miniatura")
        app.buttons["Abrir em outra aba"].firstMatch.tap()
        sleep(6)
        foto("22-link-em-outra-aba")
        XCTAssertFalse(app.alerts.firstMatch.exists, "o link virou download em vez de tocar")
    }

    func testALiveMontada() {
        abre("live.html?montada")
        XCTAssertTrue(app.webViews.staticTexts["MONTADA"].waitForExistence(timeout: 40))
        segura(100)
        XCTAssertTrue(app.buttons["Tocar no player"].firstMatch.waitForExistence(timeout: 8), "segurar na live não abriu o menu")
        sleep(6)
        foto("23-segurou-na-live")
        toca("Copiar link real")
        XCTAssertTrue(linha("Link da transmissão copiado").waitForExistence(timeout: 12), "não copiou o link da transmissão")
        foto("24-link-copiado")
        segura(100)
        toca("Tocar no player")
        XCTAssertTrue(app.buttons["Voltar ao vivo"].waitForExistence(timeout: 25), "o player não reconheceu o ao vivo")
        sleep(4)
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.3)).tap()
        sleep(1)
        foto("25-player-ao-vivo")
        XCTAssertFalse(app.staticTexts["Não deu para tocar"].exists)
    }

    /// O site tem dois players e o moderno esconde o link: o Garimpo precisa cair no que mostra.
    func testDLiveQueEscondeOLink() {
        abre("live.html?escolhe")
        XCTAssertTrue(app.webViews.staticTexts["AO VIVO ANDANDO"].waitForExistence(timeout: 40), "o site usou o player que esconde o link")
        XCTAssertTrue(app.staticTexts["Ao vivo nesta página"].waitForExistence(timeout: 10), "a faixa da live não apareceu")
        foto("31-layout-com-live")
        segura(100)
        XCTAssertTrue(app.buttons["Ver detalhes"].waitForExistence(timeout: 8), "não abriu o menu rápido")
        XCTAssertTrue(linha("/leva").exists, "o menu não mostra o link")
        sleep(1)
        foto("32-menu-rapido")
        toca("Copiar link real")
        usleep(1_500_000)
        foto("32-depois-de-copiar")
        XCTAssertTrue(linha("Link da transmissão copiado").waitForExistence(timeout: 12), "o link copiado não abre fora do site")
    }

    /// Digitar o link da live a partir da tela inicial já travou o app no iPhone.
    func testEDigitaLinkDaLive() {
        digitaLinkDaLive()
        XCTAssertTrue(app.buttons["Cancelar"].waitForNonExistence(timeout: 15), "a busca não fechou: o app travou")
        XCTAssertTrue(app.staticTexts["Ao vivo nesta página"].waitForExistence(timeout: 25), "a live não tocou")
        foto("33-live-pelo-endereco")
        toca("Início")
        XCTAssertTrue(app.buttons["Buscar ou digitar endereço"].waitForExistence(timeout: 8), "não deu para sair da live")
    }

    /// O mesmo com a página improvisada pelo WebKit. Só conta o que acontece.
    func testFLinkDaLiveCru() {
        app.launchEnvironment["GARIMPO_LINK_CRU"] = "1"
        digitaLinkDaLive()
        let fechou = app.buttons["Cancelar"].waitForNonExistence(timeout: 15)
        foto("34-link-cru")
        print("COM O MESMO LINK, CRU: a busca", fechou ? "fechou" : "FICOU PRESA")
    }

    /// Colar pelo botão de colar, que já manda abrir.
    func testGColaNoBotao() {
        let campo = novaBusca()
        let colar = app.buttons.matching(NSPredicate(format: "label IN {'Paste', 'Colar'}")).firstMatch
        XCTAssertTrue(colar.waitForExistence(timeout: 5), "sem o botão de colar")
        XCTAssertTrue(campo.exists)
        colar.tap()
        confereQueAbriu("G")
    }

    /// Colar segurando o campo e depois apertar Ir.
    func testHColaPeloMenu() {
        let campo = novaBusca()
        campo.press(forDuration: 1.2)
        let colar = app.descendants(matching: .any).matching(NSPredicate(format: "label IN {'Paste', 'Colar'} AND elementType != 9")).firstMatch
        if colar.waitForExistence(timeout: 5) { colar.tap() } else { app.menuItems.firstMatch.tap() }
        sleep(1)
        foto("35-colou-pelo-menu")
        campo.typeText("\n")
        confereQueAbriu("H")
    }

    /// Endereço embaixo: a página, a busca e a volta para cima.
    func testIEnderecoEmbaixo() {
        abre("live.html")
        XCTAssertTrue(app.staticTexts["Ao vivo nesta página"].waitForExistence(timeout: 40))
        endereco("Embaixo")
        let e = app.buttons["Recarregar"].firstMatch
        XCTAssertGreaterThan(e.frame.midY, app.frame.height / 2, "o endereço não desceu")
        foto("37-endereco-embaixo")
        app.buttons.matching(NSPredicate(format: "label CONTAINS '127.0.0.1'")).firstMatch.tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 8))
        sleep(2)
        foto("38-busca-embaixo")
        toca("Cancelar")
        XCTAssertTrue(app.buttons["Cancelar"].waitForNonExistence(timeout: 8), "a busca não fechou")
        endereco("Em cima")
        XCTAssertLessThan(e.frame.midY, app.frame.height / 2, "o endereço não voltou")
    }

    /// Marca um item da página, aumenta a área, bloqueia e desfaz.
    func testJBloqueiaItem() {
        abre("teste.html")
        menu()
        toca("Bloquear item da página")
        XCTAssertTrue(app.staticTexts["Toque no que quer bloquear"].waitForExistence(timeout: 8))
        let texto = app.webViews.staticTexts["Texto comum"].firstMatch
        let lugar = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: texto.frame.minX + 20, dy: texto.frame.midY))
        lugar.tap()
        XCTAssertTrue(app.staticTexts["Área marcada"].waitForExistence(timeout: 8), "o toque não marcou nada")
        foto("39-marcou-item")
        toca("Bloquear")
        XCTAssertTrue(texto.waitForNonExistence(timeout: 8), "o item não sumiu")
        foto("40-item-bloqueado")
        toca("Desfazer")
        XCTAssertTrue(texto.waitForExistence(timeout: 8), "desfazer não trouxe o item de volta")
        toca("Sair do bloqueio")
        XCTAssertTrue(app.buttons["Mais opções"].waitForExistence(timeout: 8))
    }

    /// Live sem link nenhum: grava a imagem da própria página.
    func testKGravaLiveSemLink() {
        abre("live.html?direta")
        XCTAssertTrue(app.webViews.staticTexts["DIRETA"].waitForExistence(timeout: 30))
        segura(100)
        toca("Gravar o que está tocando")
        XCTAssertTrue(app.staticTexts["Gravando"].waitForExistence(timeout: 10), "não começou a gravar")
        sleep(8)
        foto("41-gravando-a-pagina")
        toca("Parar a gravação da página")
        XCTAssertTrue(linha("Gravação salva").waitForExistence(timeout: 20), "não salvou a gravação")
        downloads()
        sleep(1)
        foto("42-gravacao-nos-downloads")
        app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS 'gravado'")).firstMatch.tap()
        sleep(3)
        foto("43-gravacao-tocando")
        XCTAssertFalse(app.staticTexts["Não deu para tocar"].exists)
    }

    private func endereco(_ onde: String) {
        menu()
        toca("Ajustes")
        let linha = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Barra de endereço'")).firstMatch
        XCTAssertTrue(linha.waitForExistence(timeout: 8), "sem a opção nos Ajustes")
        linha.tap()
        toca(onde)
        sleep(1)
        toca("Pronto")
        sleep(1)
    }

    private var linkComprido: String { "http://127.0.0.1:8123/vivo/mestre?token=" + String(repeating: "aB3_x-", count: 60) }

    /// Aba nova de verdade, com o link copiado.
    private func novaBusca() -> XCUIElement {
        UIPasteboard.general.string = linkComprido
        abre("teste.html")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Abas abertas'")).firstMatch.tap()
        toca("Nova aba")
        toca("Buscar ou digitar endereço")
        let campo = app.textFields.firstMatch
        XCTAssertTrue(campo.waitForExistence(timeout: 8))
        sleep(1)
        return campo
    }

    private func confereQueAbriu(_ letra: String) {
        // O computador anota o que o app está fazendo daqui a pouco
        try? "x".write(toFile: "/tmp/garimpo-fotos/abriu-\(letra).marca", atomically: true, encoding: .utf8)
        sleep(9)
        foto("36-colou-\(letra)")
        XCTAssertTrue(app.buttons["Cancelar"].waitForNonExistence(timeout: 10), "a busca não fechou: o app travou")
        XCTAssertTrue(app.staticTexts["Ao vivo nesta página"].waitForExistence(timeout: 25), "a live não tocou")
        toca("Início")
        XCTAssertTrue(app.buttons["Buscar ou digitar endereço"].waitForExistence(timeout: 8), "não deu para sair da live")
    }

    private func digitaLinkDaLive() {
        abre("teste.html")
        toca("Início")
        toca("Buscar ou digitar endereço")
        let campo = app.textFields.firstMatch
        XCTAssertTrue(campo.waitForExistence(timeout: 8))
        campo.typeText(linkComprido + "\n")
    }

    func testBGravaLive() {
        abre("live.html")
        XCTAssertTrue(app.webViews.staticTexts["AO VIVO ANDANDO"].waitForExistence(timeout: 40))
        segura(100)
        toca("Gravar ao vivo")
        sleep(1)
        downloads()
        XCTAssertTrue(linha("Gravando").waitForExistence(timeout: 10), "a gravação não começou")
        sleep(12)
        foto("26-gravando")
        toca("Parar e salvar")
        XCTAssertTrue(app.staticTexts["Em andamento"].waitForNonExistence(timeout: 40), "não virou MP4: " + app.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " | "))
        sleep(2) // a lista ainda está se arrumando
        // Só dentro da lista: o aviso "Pronto: ... ao vivo.mp4" fica uns segundos na página, atrás da folha
        // Uma foto só da tela: perguntar um por um falha quando o aviso some no meio
        print("COM O MESMO NOME:", app.debugDescription.split(separator: "\n").filter { $0.contains("ao vivo.mp4") }.map { $0.trimmingCharacters(in: .whitespaces) })
        app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS 'ao vivo.mp4'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Fechar o player"].waitForExistence(timeout: 10), "a gravação não abriu")
        sleep(3)
        foto("27-gravacao-tocando")
        XCTAssertFalse(app.staticTexts["Não deu para tocar"].exists)
        fechaPlayer()
    }

    func testCMiraEGaleria() {
        abre("fotos.html")
        menu()
        toca("Mira: tocar captura")
        XCTAssertTrue(app.buttons["Sair da mira"].waitForExistence(timeout: 5))
        let web = app.webViews.firstMatch.coordinate(withNormalizedOffset: .zero)
        web.withOffset(CGVector(dx: 90, dy: 150)).tap() // foto com camada por cima
        XCTAssertTrue(app.staticTexts["Maior versão: 800×600"].waitForExistence(timeout: 12), "não achou a versão grande")
        foto("28-mira-foto")
        toca("Fechar")
        sleep(1)
        web.withOffset(CGVector(dx: 90, dy: 350)).tap() // desenho sem link
        toca("Salvar imagem")
        XCTAssertTrue(linha("Salvo nos downloads").waitForExistence(timeout: 8))
        web.withOffset(CGVector(dx: 90, dy: 350)).tap()
        toca("Salvar como está na tela")
        sleep(2)
        toca("Sair da mira")
        XCTAssertFalse(app.webViews.staticTexts["CLICOU"].exists, "o toque passou para o site")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mídias da página'")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Fotos'")).firstMatch.tap()
        toca("Escolher todas")
        sleep(3)
        foto("29-galeria")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Baixar '")).firstMatch.tap()
        sleep(6)
        downloads()
        XCTAssertTrue(linha("grande.png").waitForExistence(timeout: 20), "a galeria não baixou a versão grande")
        foto("30-fotos-baixadas")
    }

    func test6LeituraNoturnoEJanela() {
        abre("texto.html")
        app.webViews.buttons["Abrir janela"].tap()
        XCTAssertTrue(linha("Janela bloqueada").waitForExistence(timeout: 5), "a janela não foi bloqueada")
        foto("09-janela-bloqueada")
        toca("Modo leitura")
        sleep(2)
        foto("10-leitura")
        toca("Pronto")
        menu()
        foto("11-menu")
        toca("Favoritar")
        menu()
        toca("Ajustes")
        sleep(1)
        foto("12-ajustes")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Modo noturno'")).firstMatch.tap()
        toca("Sempre")
        toca("Pronto")
        sleep(1)
        foto("13-noturno")
        menu()
        toca("Favoritos")
        XCTAssertTrue(linha("Notícia de teste").waitForExistence(timeout: 5), "não favoritou")
        toca("Histórico")
        XCTAssertTrue(linha("Notícia de teste").waitForExistence(timeout: 5), "não entrou no histórico")
        foto("14-historico")
    }

    func test7Cofre() {
        abre("teste.html")
        segura(300)
        toca("Baixar imagem")
        sleep(3)
        downloads()
        let f = linha("foto")
        XCTAssertTrue(f.waitForExistence(timeout: 20))
        f.press(forDuration: 1.2)
        toca("Guardar no cofre")
        sleep(1)
        foto("15-cofre-pede")
        if !app.alerts.firstMatch.exists { permiteFaceID() }
        let respondeu = app.alerts.firstMatch.waitForExistence(timeout: 20)
        foto("15a-cofre")
        XCTAssertTrue(respondeu, "o cofre não respondeu")
        foto("15b-cofre-aviso")
        XCTAssertTrue(app.alerts["Guardado no cofre"].exists, "cofre: " + app.alerts.firstMatch.label)
        app.alerts.buttons.firstMatch.tap()
        app.buttons["Cofre"].firstMatch.tap()
        XCTAssertTrue(linha("Os arquivos são criptografados").waitForExistence(timeout: 20), "o cofre não abriu")
        foto("16-cofre")
        linha("foto").tap()
        sleep(3)
        foto("17-foto-do-cofre")
    }

    func test8Inicio() {
        app.launch()
        sleep(3)
        menu()
        toca("Aba privada")
        sleep(1)
        foto("18-privada")
        menu()
        toca("Nova aba")
        sleep(1)
        foto("19-inicio")
    }
}
