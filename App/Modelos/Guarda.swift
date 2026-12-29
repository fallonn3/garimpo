import UIKit

struct AbaSalva: Codable {
    var id: UUID
    var url: URL?
    var titulo: String
    var estado: Data?
    var atual: Bool
}

/// Lê e grava no aparelho as abas abertas e as fotos delas.
enum Guarda {
    private static let arquivo = URL.applicationSupportDirectory.appending(path: "abas.json")
    private static let pastaDeFotos = URL.cachesDirectory.appending(path: "miniaturas", directoryHint: .isDirectory)

    static func leAbas() -> [AbaSalva] {
        guard let dados = try? Data(contentsOf: arquivo) else { return [] }
        return (try? JSONDecoder().decode([AbaSalva].self, from: dados)) ?? []
    }

    static func salvaAbas(_ abas: [AbaSalva]) {
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(abas).write(to: arquivo, options: .atomic)
        } catch {
            print("Não deu para guardar as abas: \(error)")
        }
    }

    private static func foto(_ id: UUID) -> URL { pastaDeFotos.appending(path: "\(id.uuidString).jpg") }

    static func salvaFoto(_ imagem: UIImage, id: UUID) {
        guard let dados = imagem.jpegData(compressionQuality: 0.7) else { return }
        try? FileManager.default.createDirectory(at: pastaDeFotos, withIntermediateDirectories: true)
        try? dados.write(to: foto(id), options: .atomic)
    }

    static func leFoto(id: UUID) -> UIImage? { UIImage(contentsOfFile: foto(id).path) }

    static func apagaFoto(id: UUID) { try? FileManager.default.removeItem(at: foto(id)) }

    /// Apaga fotos de abas que não existem mais.
    static func limpaFotos(menos ids: Set<UUID>) {
        let nomes = (try? FileManager.default.contentsOfDirectory(at: pastaDeFotos, includingPropertiesForKeys: nil)) ?? []
        for f in nomes where !ids.contains(where: { $0.uuidString == f.deletingPathExtension().lastPathComponent }) {
            try? FileManager.default.removeItem(at: f)
        }
    }
}
