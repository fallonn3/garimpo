import Foundation

/// Um quadro tirado do vídeo. Tempos no relógio de 90 kHz do formato.
public struct Quadro: Sendable {
    public var dados: [UInt8]
    public var pts: Int64
    public var dts: Int64
    public var chave: Bool
}

/// Abre pedaços .ts (HLS antigo) e devolve H.264 e AAC sem recodificar, então não perde qualidade.
public final class LeitorTS {
    public private(set) var video: [Quadro] = []
    public private(set) var audio: [Quadro] = []
    /// Configuração do H.264
    public private(set) var sps: [UInt8] = []
    public private(set) var pps: [UInt8] = []
    /// Configuração do AAC
    public private(set) var taxa = 0
    public private(set) var canais = 0
    public private(set) var perfil = 0
    /// Achou uma faixa que não sabemos ler (HEVC, MP3, AC-3...)
    public private(set) var estranho = false

    private struct Montagem { var bytes: [UInt8] = []; var ativo = false }
    private var pidPMT = -1, pidVideo = -1, pidAudio = -1
    private var montando: [Int: Montagem] = [:]
    private var sobraAAC: [UInt8] = []
    private var proximoAudio: Int64?
    private var ajuste: Int64 = 0
    private var ultimo: Int64 = 0
    private var temUltimo = false
    private var recomecou = false

    public init() {}

    /// Entrega os quadros prontos e esvazia a lista, para a memória não crescer.
    public func retira() -> (video: [Quadro], audio: [Quadro]) {
        defer { video = []; audio = [] }
        return (video, audio)
    }

    public func le(_ dados: Data, quebra: Bool = false) {
        if quebra { termina(); recomecou = temUltimo; proximoAudio = nil; sobraAAC = [] }
        let b = [UInt8](dados)
        // Som puro (.aac), às vezes com etiqueta ID3 na frente
        var i = pulaID3(b)
        if i + 1 < b.count, b[i] == 0xFF, b[i + 1] & 0xF6 == 0xF0 {
            leAAC(Array(b[i...]), pts: nil)
            return
        }
        while i + 376 < b.count, !(b[i] == 0x47 && b[i + 188] == 0x47) { i += 1 }
        while i + 188 <= b.count {
            if b[i] != 0x47 { i += 1; continue }
            pacote(b, i)
            i += 188
        }
        // Cada pedaço do HLS é inteiro: dá para fechar o que ficou aberto
        termina()
    }

    private func pulaID3(_ b: [UInt8]) -> Int {
        guard b.count > 10, b[0] == 0x49, b[1] == 0x44, b[2] == 0x33 else { return 0 }
        return 10 + (Int(b[6]) << 21 | Int(b[7]) << 14 | Int(b[8]) << 7 | Int(b[9]))
    }

    private func pacote(_ b: [UInt8], _ i: Int) {
        let comeca = b[i + 1] & 0x40 != 0
        let pid = Int(b[i + 1] & 0x1F) << 8 | Int(b[i + 2])
        let controle = b[i + 3] >> 4 & 3
        guard controle & 1 != 0 else { return }
        var p = i + 4
        let fim = i + 188
        if controle & 2 != 0 { p += 1 + Int(b[p]) }
        guard p < fim else { return }

        if pid == 0 || pid == pidPMT {
            guard comeca else { return }
            tabela(b, p + 1 + Int(b[p]), fim, pat: pid == 0)
        } else if pid == pidVideo || pid == pidAudio {
            if comeca { fecha(pid); montando[pid, default: Montagem()].ativo = true }
            if montando[pid]?.ativo == true { montando[pid]!.bytes.append(contentsOf: b[p..<fim]) }
        }
    }

    private func tabela(_ b: [UInt8], _ ini: Int, _ fimPacote: Int, pat: Bool) {
        guard ini + 12 <= fimPacote else { return }
        let fim = min(ini + 3 + (Int(b[ini + 1] & 0x0F) << 8 | Int(b[ini + 2])) - 4, fimPacote)
        if pat {
            var p = ini + 8
            while p + 4 <= fim {
                let programa = Int(b[p]) << 8 | Int(b[p + 1])
                if programa != 0 { pidPMT = Int(b[p + 2] & 0x1F) << 8 | Int(b[p + 3]); return }
                p += 4
            }
        } else {
            var p = ini + 12 + (Int(b[ini + 10] & 0x0F) << 8 | Int(b[ini + 11]))
            while p + 5 <= fim {
                let pid = Int(b[p + 1] & 0x1F) << 8 | Int(b[p + 2])
                switch b[p] {
                case 0x1B: if pidVideo < 0 { pidVideo = pid }
                case 0x0F: if pidAudio < 0 { pidAudio = pid }
                case 0x24, 0x03, 0x04, 0x81, 0x87, 0x11, 0xDB, 0xCF: estranho = true
                default: break
                }
                p += 5 + (Int(b[p + 3] & 0x0F) << 8 | Int(b[p + 4]))
            }
        }
    }

    public func termina() {
        if pidVideo >= 0 { fecha(pidVideo) }
        if pidAudio >= 0 { fecha(pidAudio) }
    }

    private func fecha(_ pid: Int) {
        guard let m = montando[pid], m.ativo else { return }
        montando[pid] = Montagem()
        let b = m.bytes
        guard b.count > 9, b[0] == 0, b[1] == 0, b[2] == 1 else { return }
        let inicio = 9 + Int(b[8])
        guard inicio <= b.count, b[7] & 0x80 != 0, b.count >= 14 else { return }
        var pts = tempo(b, 9)
        var dts = b[7] & 0x40 != 0 && b.count >= 19 ? tempo(b, 14) : pts
        if recomecou {
            ajuste = ultimo + 3000 - dts
            recomecou = false
        }
        pts += ajuste
        dts += ajuste
        // O relógio do formato dá a volta a cada 26 horas
        if temUltimo, dts < ultimo - (1 << 32) { ajuste += 1 << 33; pts += 1 << 33; dts += 1 << 33 }
        ultimo = max(ultimo, dts)
        temUltimo = true
        if pid == pidVideo { leH264(b, inicio, pts, dts) } else { leAAC(Array(b[inicio...]), pts: pts) }
    }

    private func tempo(_ b: [UInt8], _ p: Int) -> Int64 {
        Int64(b[p] >> 1 & 7) << 30 | Int64(b[p + 1]) << 22 | Int64(b[p + 2] >> 1) << 15 | Int64(b[p + 3]) << 7 | Int64(b[p + 4] >> 1)
    }

    /// Troca os marcadores 00 00 01 por tamanhos, que é como o MP4 guarda.
    private func leH264(_ b: [UInt8], _ inicio: Int, _ pts: Int64, _ dts: Int64) {
        var saida: [UInt8] = []
        saida.reserveCapacity(b.count - inicio + 32)
        var chave = false
        var marcas: [(Int, Int)] = [] // (onde começa o marcador, onde começa o conteúdo)
        var i = inicio
        b.withUnsafeBufferPointer { b in
            while i + 3 <= b.count {
                if b[i + 2] > 1 { i += 3 } else if b[i] == 0, b[i + 1] == 0, b[i + 2] == 1 { marcas.append((i, i + 3)); i += 3 } else { i += 1 }
            }
        }
        for (n, m) in marcas.enumerated() {
            var fim = n + 1 < marcas.count ? marcas[n + 1].0 : b.count
            while fim > m.1, b[fim - 1] == 0 { fim -= 1 }
            guard fim > m.1 else { continue }
            switch b[m.1] & 0x1F {
            case 7: if sps.isEmpty { sps = Array(b[m.1..<fim]) }
            case 8: if pps.isEmpty { pps = Array(b[m.1..<fim]) }
            case 9, 12: break
            case let tipo:
                if tipo == 5 { chave = true }
                let t = fim - m.1
                saida += [UInt8(t >> 24 & 255), UInt8(t >> 16 & 255), UInt8(t >> 8 & 255), UInt8(t & 255)]
                saida.append(contentsOf: b[m.1..<fim])
            }
        }
        // Antes do primeiro quadro-chave não dá para mostrar nada
        guard !saida.isEmpty, !sps.isEmpty, !pps.isEmpty else { return }
        video.append(Quadro(dados: saida, pts: pts, dts: dts, chave: chave))
    }

    private static let taxas = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350]

    private func leAAC(_ novos: [UInt8], pts: Int64?) {
        let b = sobraAAC + novos
        if let pts, proximoAudio.map({ abs($0 - pts) > 9000 }) ?? true { proximoAudio = pts }
        var i = 0
        while i + 7 <= b.count {
            guard b[i] == 0xFF, b[i + 1] & 0xF6 == 0xF0 else { i += 1; continue }
            let tamanho = Int(b[i + 3] & 3) << 11 | Int(b[i + 4]) << 3 | Int(b[i + 5] >> 5)
            let cabecalho = b[i + 1] & 1 == 1 ? 7 : 9
            guard tamanho > cabecalho else { i += 1; continue }
            if i + tamanho > b.count { break }
            let indice = Int(b[i + 2] >> 2 & 15)
            if taxa == 0, indice < Self.taxas.count {
                taxa = Self.taxas[indice]
                perfil = Int(b[i + 2] >> 6) + 1
                canais = Int(b[i + 2] & 1) << 2 | Int(b[i + 3] >> 6)
            }
            if taxa > 0 {
                let t = proximoAudio ?? 0
                audio.append(Quadro(dados: Array(b[(i + cabecalho)..<(i + tamanho)]), pts: t, dts: t, chave: true))
                proximoAudio = t + Int64(1024 * 90000 / taxa)
            }
            i += tamanho
        }
        sobraAAC = i < b.count ? Array(b[i...]) : []
    }
}
