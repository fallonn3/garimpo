import Foundation

/// Uma live em fMP4 vem com o relógio contando desde o começo da transmissão.
/// Aqui cada pedaço ganha o tempo certo para a gravação começar no zero e não ter buracos.
public struct RelogioFmp4 {
    private struct Faixa { var desconto: UInt64; var proximo: UInt64 }
    private var faixas: [UInt32: Faixa] = [:]

    public init() {}

    /// `quebra`: houve um buraco antes deste pedaço.
    public mutating func acerta(_ dados: Data, quebra: Bool) -> Data {
        var b = [UInt8](dados)
        var refeitas: Set<UInt32> = []
        for (ini, fim, tipo) in Self.caixas(b, 0, b.count) where tipo == "moof" {
            for (ti, tf, tt) in Self.caixas(b, ini, fim) where tt == "traf" {
                var id: UInt32 = 0, padrao: UInt64 = 0, duracao: UInt64 = 0, onde: (Int, Bool)?
                for (i, f, t) in Self.caixas(b, ti, tf) {
                    if t == "tfhd", f - i >= 8 {
                        let marcas = Self.n(b, i, 4) & 0xFFFFFF
                        id = UInt32(Self.n(b, i + 4, 4))
                        var p = i + 8
                        if marcas & 1 != 0 { p += 8 }
                        if marcas & 2 != 0 { p += 4 }
                        if marcas & 8 != 0, p + 4 <= f { padrao = Self.n(b, p, 4) }
                    } else if t == "tfdt", f - i >= 8 {
                        onde = (i + 4, b[i] == 1)
                    } else if t == "trun", f - i >= 8 {
                        let marcas = Self.n(b, i, 4) & 0xFFFFFF, quantos = Int(Self.n(b, i + 4, 4))
                        guard marcas & 0x100 != 0 else { duracao += UInt64(quantos) * padrao; continue }
                        var p = i + 8
                        if marcas & 1 != 0 { p += 4 }
                        if marcas & 4 != 0 { p += 4 }
                        let passo = [0x100, 0x200, 0x400, 0x800].reduce(0) { $0 + (Int(marcas) & $1 != 0 ? 4 : 0) }
                        for _ in 0..<quantos where p + passo <= f { duracao += Self.n(b, p, 4); p += passo }
                    }
                }
                guard let (p, longo) = onde, p + (longo ? 8 : 4) <= tf else { continue }
                let antes = Self.n(b, p, longo ? 8 : 4)
                var faixa = faixas[id] ?? Faixa(desconto: antes, proximo: 0)
                if faixas[id] != nil, quebra && !refeitas.contains(id) || antes < faixa.desconto { faixa.desconto = antes &- faixa.proximo }
                refeitas.insert(id)
                let novo = antes &- faixa.desconto
                for k in 0..<(longo ? 8 : 4) { b[p + k] = UInt8(truncatingIfNeeded: novo >> UInt64(8 * ((longo ? 7 : 3) - k))) }
                faixa.proximo = novo &+ duracao
                faixas[id] = faixa
            }
        }
        return Data(b)
    }

    private static func n(_ b: [UInt8], _ i: Int, _ t: Int) -> UInt64 { (0..<t).reduce(0) { $0 << 8 | UInt64(b[i + $1]) } }

    /// Caixas entre `ini` e `fim`: começo e fim do conteúdo e o nome.
    private static func caixas(_ b: [UInt8], _ ini: Int, _ fim: Int) -> [(Int, Int, String)] {
        var saida: [(Int, Int, String)] = [], i = ini
        while i + 8 <= fim {
            var tamanho = Int(n(b, i, 4)), cabeca = 8
            if tamanho == 1, i + 16 <= fim { tamanho = Int(truncatingIfNeeded: n(b, i + 8, 8)); cabeca = 16 }
            if tamanho == 0 { tamanho = fim - i }
            guard tamanho >= cabeca, tamanho <= fim - i else { break }
            saida.append((i + cabeca, i + tamanho, String(decoding: b[(i + 4)..<(i + 8)], as: UTF8.self)))
            i += tamanho
        }
        return saida
    }
}
