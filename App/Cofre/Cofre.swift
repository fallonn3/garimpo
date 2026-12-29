import CryptoKit
import Foundation
import LocalAuthentication
import Nucleo
import Security

struct ItemDoCofre: Codable, Identifiable, Equatable {
    var id = UUID()
    var nome: String
    var categoria: Categoria
    var bytes: Int64
    var criado = Date()
}

/// Arquivos criptografados (AES-256). A chave fica no Chaveiro do iPhone e só sai com Face ID ou senha.
@MainActor
@Observable
final class Cofre {
    static let shared = Cofre()
    private(set) var itens: [ItemDoCofre] = []
    private(set) var aberto = false
    private(set) var trabalhando = false
    var erro: String?
    /// Cópia aberta para ver agora
    var vendo: URL? { didSet { if vendo == nil, let oldValue { try? FileManager.default.removeItem(at: oldValue) } } }
    var emUso: Bool { aberto || vendo != nil || Tocador.shared.tocaDoCofre }
    @ObservationIgnored private var chave: SymmetricKey?

    private static let pasta = URL.applicationSupportDirectory.appending(path: "cofre", directoryHint: .isDirectory)
    private static let indice = pasta.appendingPathComponent("indice")
    private static let abertos = FileManager.default.temporaryDirectory.appending(path: "cofre-aberto", directoryHint: .isDirectory)

    private init() { try? FileManager.default.removeItem(at: Self.abertos) }

    func abre() async {
        guard !aberto else { return }
        guard Tranca.disponivel else { erro = "Crie uma senha no iPhone (Ajustes, Face ID e Código) para usar o cofre."; return }
        guard let contexto = await Tranca.shared.autentica("Abrir o cofre") else { return }
        do {
            try FileManager.default.createDirectory(at: Self.pasta, withIntermediateDirectories: true)
            var p = Self.pasta, v = URLResourceValues()
            v.isExcludedFromBackup = true // sem a chave, que não sai do aparelho, a cópia não serviria
            try? p.setResourceValues(v)
            let k = try Self.leChave(contexto)
            if let d = try? Data(contentsOf: Self.indice) {
                itens = try JSONDecoder().decode([ItemDoCofre].self, from: AES.GCM.open(.init(combined: d), using: k))
            }
            chave = k
            aberto = true
        } catch {
            erro = "Não consegui abrir o cofre: \(error.localizedDescription)"
        }
    }

    func fecha() {
        chave = nil
        itens = []
        aberto = false
        // Se algo do cofre está tocando, o próprio player apaga a cópia no fim
        if vendo == nil && !Tocador.shared.tocaDoCofre { try? FileManager.default.removeItem(at: Self.abertos) }
    }

    /// Criptografa, confere e só então apaga o original.
    func guarda(_ item: Item) async {
        guard let chave, let origem = item.arquivo, !item.hls else { return }
        trabalhando = true
        defer { trabalhando = false }
        let novo = ItemDoCofre(nome: item.nome, categoria: item.categoria, bytes: item.bytes)
        let destino = Self.pasta.appendingPathComponent(novo.id.uuidString)
        do {
            try await Task.detached {
                try Cifra.fecha(origem, em: destino, chave: chave, id: novo.id)
                try Cifra.confere(destino, igual: origem, chave: chave, id: novo.id)
            }.value
            itens.insert(novo, at: 0)
            try salva()
            Baixador.shared.apaga(item.id)
        } catch {
            itens.removeAll { $0.id == novo.id }
            try? FileManager.default.removeItem(at: destino)
            erro = "Não deu para guardar “\(item.nome)”. O original continua nos downloads."
        }
    }

    /// Abre uma cópia temporária, protegida pelo iPhone enquanto ele está bloqueado.
    func copia(_ i: ItemDoCofre) async -> URL? {
        guard let chave else { return nil }
        trabalhando = true
        defer { trabalhando = false }
        let pasta = Self.abertos.appendingPathComponent(UUID().uuidString)
        let destino = pasta.appendingPathComponent(i.nome), origem = Self.pasta.appendingPathComponent(i.id.uuidString)
        do {
            try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            try await Task.detached { try Cifra.abre(origem, em: destino, chave: chave, id: i.id) }.value
            return destino
        } catch {
            erro = "Este arquivo do cofre não abriu: \(error.localizedDescription)"
            return nil
        }
    }

    func devolve(_ i: ItemDoCofre) async {
        guard let c = await copia(i) else { return }
        if Baixador.shared.importa(c, move: true) { apaga(i) } else { erro = "Não deu para tirar do cofre." }
    }

    func apaga(_ i: ItemDoCofre) {
        itens.removeAll { $0.id == i.id }
        try? salva()
        try? FileManager.default.removeItem(at: Self.pasta.appendingPathComponent(i.id.uuidString))
    }

    private func salva() throws {
        guard let chave else { return }
        guard let d = try AES.GCM.seal(JSONEncoder().encode(itens), using: chave).combined else { throw ErroDeMidia("cofre") }
        try d.write(to: Self.indice, options: [.atomic, .completeFileProtection])
    }

    // MARK: Chaveiro

    private static func leChave(_ contexto: LAContext) throws -> SymmetricKey {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "garimpo.cofre", kSecAttrAccount as String: "chave"]
        var achado: CFTypeRef?
        let r = SecItemCopyMatching(base.merging([kSecReturnData as String: true, kSecUseAuthenticationContext as String: contexto]) { a, _ in a } as CFDictionary, &achado)
        if r == errSecSuccess, let d = achado as? Data { return SymmetricKey(data: d) }
        guard r == errSecItemNotFound else { throw ErroDeMidia("o Chaveiro respondeu \(r)") }
        // Já existe cofre e a chave sumiu: criar outra por cima só esconderia o problema
        guard !FileManager.default.fileExists(atPath: indice.path) else { throw ErroDeMidia("a chave deste cofre não está mais no iPhone") }
        // userPresence: o próprio iPhone só entrega a chave com Face ID ou senha
        guard let regra = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .userPresence, nil) else { throw ErroDeMidia("o Chaveiro não aceitou a trava") }
        let nova = SymmetricKey(size: .bits256)
        let dados = nova.withUnsafeBytes { Data($0) }
        let s = SecItemAdd(base.merging([kSecValueData as String: dados, kSecAttrAccessControl as String: regra]) { a, _ in a } as CFDictionary, nil)
        guard s == errSecSuccess else { throw ErroDeMidia("o Chaveiro respondeu \(s)") }
        return nova
    }
}

/// Criptografa em blocos de 1 MB, para caber vídeo grande sem encher a memória.
/// Cada bloco leva o número dele e se é o último: trocar a ordem ou cortar o arquivo é percebido.
enum Cifra {
    private static let bloco = 1 << 20

    private static func marca(_ id: UUID, _ n: Int, _ ultimo: Bool) -> Data { Data("\(id.uuidString)|\(n)|\(ultimo)".utf8) }

    static func fecha(_ origem: URL, em destino: URL, chave: SymmetricKey, id: UUID) throws {
        FileManager.default.createFile(atPath: destino.path, contents: nil, attributes: [.protectionKey: FileProtectionType.complete])
        let e = try FileHandle(forReadingFrom: origem), s = try FileHandle(forWritingTo: destino)
        defer { try? e.close(); try? s.close() }
        var atual = try e.read(upToCount: bloco) ?? Data(), n = 0
        while true {
            let proximo = try e.read(upToCount: bloco) ?? Data()
            let c = try AES.GCM.seal(atual, using: chave, authenticating: marca(id, n, proximo.isEmpty))
            try s.write(contentsOf: c.combined!)
            if proximo.isEmpty { return }
            atual = proximo
            n += 1
        }
    }

    private static func percorre(_ origem: URL, chave: SymmetricKey, id: UUID, _ usa: (Data) throws -> Void) throws {
        let e = try FileHandle(forReadingFrom: origem)
        defer { try? e.close() }
        var atual = try e.read(upToCount: bloco + 28) ?? Data(), n = 0
        while true {
            let proximo = try e.read(upToCount: bloco + 28) ?? Data()
            try usa(AES.GCM.open(.init(combined: atual), using: chave, authenticating: marca(id, n, proximo.isEmpty)))
            if proximo.isEmpty { return }
            atual = proximo
            n += 1
        }
    }

    static func abre(_ origem: URL, em destino: URL, chave: SymmetricKey, id: UUID) throws {
        // Protegido, mas sem cortar um vídeo que já está tocando quando a tela apaga
        FileManager.default.createFile(atPath: destino.path, contents: nil, attributes: [.protectionKey: FileProtectionType.completeUnlessOpen])
        let s = try FileHandle(forWritingTo: destino)
        defer { try? s.close() }
        try percorre(origem, chave: chave, id: id) { try s.write(contentsOf: $0) }
    }

    static func confere(_ cofre: URL, igual original: URL, chave: SymmetricKey, id: UUID) throws {
        let o = try FileHandle(forReadingFrom: original)
        defer { try? o.close() }
        try percorre(cofre, chave: chave, id: id) { d in
            guard try (o.read(upToCount: max(d.count, 1)) ?? Data()) == d else { throw ErroDeMidia("A cópia saiu diferente.") }
        }
    }
}
