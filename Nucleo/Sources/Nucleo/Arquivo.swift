import Foundation

public enum Categoria: String, Codable, CaseIterable, Identifiable, Sendable {
    case video, audio, imagem, outro
    public var id: String { rawValue }
    public var nome: String {
        switch self {
        case .video: return "Vídeos"
        case .audio: return "Áudios"
        case .imagem: return "Imagens"
        case .outro: return "Outros"
        }
    }

    public init(final: String) {
        switch final.lowercased() {
        case "mp4", "m4v", "mov", "webm", "mkv", "avi", "3gp", "ts", "movpkg": self = .video
        case "mp3", "m4a", "aac", "wav", "flac", "ogg", "opus": self = .audio
        case "jpg", "jpeg", "png", "gif", "webp", "heic", "avif", "bmp", "svg": self = .imagem
        default: self = .outro
        }
    }
}

public enum NomeDeArquivo {
    /// Monta um nome seguro. `titulo` ganha do nome do link, que costuma ser um código sem sentido.
    public static func monta(titulo: String, sugerido: String?, url: URL, mime: String?) -> String {
        let doServidor = limpa(sugerido ?? "")
        let doLink = limpa(url.lastPathComponent)
        let final = [extensao(doServidor), extensao(doLink), porMime(mime)].first { !$0.isEmpty } ?? ""
        let base = [limpa(titulo), semFinal(doServidor), semFinal(doLink)].first { !$0.isEmpty } ?? "Arquivo"
        let curta = String(base.prefix(90)).trimmingCharacters(in: .whitespaces)
        return final.isEmpty ? curta : "\(curta).\(final)"
    }

    /// "a.mp4" já existe? Tenta "a (2).mp4", "a (3).mp4"...
    public static func livre(_ nome: String, existe: (String) -> Bool) -> String {
        guard existe(nome) else { return nome }
        let final = extensao(nome), base = semFinal(nome)
        var n = 2
        while true {
            let tentativa = final.isEmpty ? "\(base) (\(n))" : "\(base) (\(n)).\(final)"
            if !existe(tentativa) { return tentativa }
            n += 1
        }
    }

    static func limpa(_ nome: String) -> String {
        let proibidos = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        let partes = nome.components(separatedBy: proibidos).joined(separator: " ")
        let junto = partes.split(separator: " ").joined(separator: " ")
        // Ponto no começo esconderia o arquivo
        return junto.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    }

    /// Final do arquivo, só se parecer um de verdade ("v1.2 final" não tem).
    static func extensao(_ nome: String) -> String {
        guard let i = nome.lastIndex(of: "."), i != nome.startIndex else { return "" }
        let e = nome[nome.index(after: i)...].lowercased()
        return (1...6).contains(e.count) && e.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? e : ""
    }

    static func semFinal(_ nome: String) -> String {
        let e = extensao(nome)
        return e.isEmpty ? nome : String(nome.dropLast(e.count + 1))
    }

    static func porMime(_ mime: String?) -> String {
        switch mime?.lowercased().split(separator: ";").first.map(String.init) ?? "" {
        case "video/mp4": return "mp4"
        case "video/quicktime": return "mov"
        case "video/webm": return "webm"
        case "audio/mpeg", "audio/mp3": return "mp3"
        case "audio/mp4", "audio/x-m4a": return "m4a"
        case "audio/aac": return "aac"
        case "audio/wav", "audio/x-wav": return "wav"
        case "audio/ogg": return "ogg"
        case "image/jpeg": return "jpg"
        case "image/png": return "png"
        case "image/gif": return "gif"
        case "image/webp": return "webp"
        case "image/heic": return "heic"
        case "image/avif": return "avif"
        case "image/svg+xml": return "svg"
        case "application/pdf": return "pdf"
        case "application/zip": return "zip"
        case "text/plain": return "txt"
        default: return ""
        }
    }
}
