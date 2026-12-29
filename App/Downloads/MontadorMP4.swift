import AVFoundation
import Nucleo

struct ErroDeMidia: LocalizedError {
    let errorDescription: String?
    init(_ t: String) { errorDescription = t }
    var criptografia: Bool { errorDescription?.contains("criptografad") ?? false }
}

/// Junta os pedaços do HLS num MP4 comum, sem recodificar: rápido e sem perder qualidade.
enum MontadorMP4 {
    static func monta(video: [(URL, Bool)], videoFmp4: Bool, audio: [(URL, Bool)], audioFmp4: Bool, em pasta: URL) async throws -> URL {
        let v = try await faixa(video, fmp4: videoFmp4, destino: pasta.appendingPathComponent("faixa-v.mp4"))
        let a = audio.isEmpty ? nil : try await faixa(audio, fmp4: audioFmp4, destino: pasta.appendingPathComponent("faixa-a.mp4"))
        // O .ts com som junto já sai pronto
        if a == nil && !videoFmp4 { return v }
        let pronto = pasta.appendingPathComponent("pronto.mp4")
        do {
            try await junta(v, a, em: pronto)
            return pronto
        } catch {
            // Sem som separado, o arquivo emendado já toca
            if a == nil { return v }
            throw error
        }
    }

    private static func faixa(_ pedacos: [(URL, Bool)], fmp4: Bool, destino: URL) async throws -> URL {
        try? FileManager.default.removeItem(at: destino)
        if fmp4 {
            // No formato novo, cabeçalho + pedaços em sequência já é um MP4
            FileManager.default.createFile(atPath: destino.path, contents: nil)
            let saida = try FileHandle(forWritingTo: destino)
            defer { try? saida.close() }
            var relogio = RelogioFmp4()
            for (p, quebra) in pedacos { try saida.write(contentsOf: relogio.acerta(Data(contentsOf: p), quebra: quebra)) }
        } else {
            try await Gravador(destino).grava(pedacos)
        }
        return destino
    }

    private static func junta(_ video: URL, _ audio: URL?, em destino: URL) async throws {
        try? FileManager.default.removeItem(at: destino)
        let tudo = AVMutableComposition()
        var fontes: [(AVURLAsset, AVMediaType)] = [(AVURLAsset(url: video), .video)]
        fontes.append((AVURLAsset(url: audio ?? video), .audio))
        for (fonte, tipo) in fontes {
            guard let t = try await fonte.loadTracks(withMediaType: tipo).first else { continue }
            let nova = tudo.addMutableTrack(withMediaType: tipo, preferredTrackID: kCMPersistentTrackID_Invalid)
            let faixa = try await t.load(.timeRange)
            try nova?.insertTimeRange(faixa, of: t, at: .zero)
            if tipo == .video { nova?.preferredTransform = try await t.load(.preferredTransform) }
        }
        guard !tudo.tracks.isEmpty, let sai = AVAssetExportSession(asset: tudo, presetName: AVAssetExportPresetPassthrough) else {
            throw ErroDeMidia("O formato deste vídeo não vira MP4.")
        }
        sai.outputURL = destino
        sai.outputFileType = .mp4
        sai.shouldOptimizeForNetworkUse = true
        await sai.export()
        if sai.status != .completed { throw sai.error ?? ErroDeMidia("Não deu para montar o MP4.") }
    }
}

/// Grava os quadros tirados do .ts num MP4.
private final class Gravador {
    private let destino: URL
    private var escritor: AVAssetWriter!
    private var video: AVAssetWriterInput?, audio: AVAssetWriterInput?
    private var formatoV: CMFormatDescription?, formatoA: CMFormatDescription?
    private var zero: Int64 = 0
    private var esperaV: Quadro?

    init(_ destino: URL) { self.destino = destino }

    func grava(_ pedacos: [(URL, Bool)]) async throws {
        let leitor = LeitorTS()
        for (p, quebra) in pedacos {
            try Task.checkCancellation()
            leitor.le(try Data(contentsOf: p), quebra: quebra)
            let (v, a) = leitor.retira()
            if escritor == nil { try prepara(leitor, v, a) }
            try await escreve(v, a)
        }
        guard escritor != nil else { throw ErroDeMidia("Não achei vídeo nem som nos pedaços.") }
        if let ultimo = esperaV { try await manda(ultimo, duracao: 3000, video, formatoV) }
        video?.markAsFinished()
        audio?.markAsFinished()
        await escritor.finishWriting()
        if escritor.status != .completed { throw escritor.error ?? ErroDeMidia("Não deu para gravar o MP4.") }
    }

    private func prepara(_ l: LeitorTS, _ v: [Quadro], _ a: [Quadro]) throws {
        // Faixa em formato que não conhecemos: melhor avisar do que entregar um vídeo mudo
        if l.estranho { throw ErroDeMidia("Este vídeo usa um formato que não vira MP4. Baixe na opção “Dentro do Garimpo”.") }
        if v.isEmpty && a.isEmpty { return }
        escritor = try AVAssetWriter(outputURL: destino, fileType: .mp4)
        if !v.isEmpty {
            l.sps.withUnsafeBufferPointer { s in
                l.pps.withUnsafeBufferPointer { p in
                    let ponteiros = [s.baseAddress!, p.baseAddress!], tamanhos = [s.count, p.count]
                    _ = CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: 2, parameterSetPointers: ponteiros, parameterSetSizes: tamanhos, nalUnitHeaderLength: 4, formatDescriptionOut: &formatoV)
                }
            }
            guard formatoV != nil else { throw ErroDeMidia("Não entendi a imagem deste vídeo.") }
            video = entrada(.video, formatoV)
        }
        if !a.isEmpty {
            var d = AudioStreamBasicDescription(mSampleRate: Double(l.taxa), mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: UInt32(l.perfil), mBytesPerPacket: 0, mFramesPerPacket: 1024, mBytesPerFrame: 0, mChannelsPerFrame: UInt32(max(l.canais, 1)), mBitsPerChannel: 0, mReserved: 0)
            let taxas = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350]
            let i = taxas.firstIndex(of: l.taxa) ?? 4
            // Configuração do AAC em 2 bytes: perfil, taxa e canais
            let c: [UInt8] = [UInt8(l.perfil << 3 | i >> 1), UInt8((i & 1) << 7 | max(l.canais, 1) << 3)]
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &d, layoutSize: 0, layout: nil, magicCookieSize: c.count, magicCookie: c, extensions: nil, formatDescriptionOut: &formatoA)
            guard formatoA != nil else { throw ErroDeMidia("Não entendi o som deste vídeo.") }
            audio = entrada(.audio, formatoA)
        }
        zero = min(v.map(\.pts).min() ?? .max, a.first?.pts ?? .max)
        guard escritor.startWriting() else { throw escritor.error ?? ErroDeMidia("Não deu para gravar o MP4.") }
        escritor.startSession(atSourceTime: .zero)
    }

    private func entrada(_ tipo: AVMediaType, _ formato: CMFormatDescription?) -> AVAssetWriterInput {
        let e = AVAssetWriterInput(mediaType: tipo, outputSettings: nil, sourceFormatHint: formato)
        e.expectsMediaDataInRealTime = true // não segura uma faixa esperando a outra
        escritor.add(e)
        return e
    }

    private func escreve(_ v: [Quadro], _ a: [Quadro]) async throws {
        guard escritor != nil else { return }
        var i = 0
        // Som e imagem caminham juntos, em ordem de tempo
        for q in v {
            while i < a.count, a[i].dts <= q.dts { try await manda(a[i], duracao: nil, audio, formatoA); i += 1 }
            if let antes = esperaV { try await manda(antes, duracao: max(q.dts - antes.dts, 1), video, formatoV) }
            esperaV = q
        }
        while i < a.count { try await manda(a[i], duracao: nil, audio, formatoA); i += 1 }
    }

    private func manda(_ q: Quadro, duracao: Int64?, _ entrada: AVAssetWriterInput?, _ formato: CMFormatDescription?) async throws {
        guard let entrada, let formato else { return }
        while !entrada.isReadyForMoreMediaData {
            if escritor.status != .writing { throw escritor.error ?? ErroDeMidia("Não deu para gravar o MP4.") }
            try await Task.sleep(for: .milliseconds(3))
        }
        var bloco: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: q.dados.count, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: q.dados.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &bloco)
        guard let bloco else { throw ErroDeMidia("Faltou memória.") }
        _ = q.dados.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: bloco, offsetIntoDestination: 0, dataLength: q.dados.count) }
        let relogio: Int32 = 90000
        var tempo = CMSampleTimingInfo(
            duration: duracao.map { CMTime(value: $0, timescale: relogio) } ?? CMTime(value: 1024, timescale: CMTimeScale(CMAudioFormatDescriptionGetStreamBasicDescription(formato)?.pointee.mSampleRate ?? 44100)),
            presentationTimeStamp: CMTime(value: max(q.pts - zero, 0), timescale: relogio),
            decodeTimeStamp: duracao == nil ? .invalid : CMTime(value: q.dts - zero, timescale: relogio))
        var tamanho = q.dados.count
        var amostra: CMSampleBuffer?
        CMSampleBufferCreateReady(allocator: nil, dataBuffer: bloco, formatDescription: formato, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &tempo, sampleSizeEntryCount: 1, sampleSizeArray: &tamanho, sampleBufferOut: &amostra)
        guard let amostra else { throw ErroDeMidia("Um quadro veio estragado.") }
        if !q.chave, let marcas = CMSampleBufferGetSampleAttachmentsArray(amostra, createIfNecessary: true) as? [NSMutableDictionary] {
            marcas.first?[kCMSampleAttachmentKey_NotSync as NSString] = true
        }
        guard entrada.append(amostra) else { throw escritor.error ?? ErroDeMidia("Não deu para gravar o MP4.") }
    }
}
