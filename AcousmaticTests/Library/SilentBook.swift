import AVFoundation
import Foundation

/// A real audiobook file with nothing but silence in it, made for one test.
struct SilentBook {
    var seconds = 10
    var title: String?
    var album: String?
    var artist: String?
    var cover: Data?
    /// In a track of their own, the way Apple does it.
    var appleChapters: [Mark] = []
    var neroChapters: [Mark] = []
    /// What the file says about itself comes before the audio, like in most downloads.
    var startsWithDetails = false

    func write(to file: URL) async throws {
        let writer = try AVAssetWriter(outputURL: file, fileType: .m4a)
        writer.shouldOptimizeForNetworkUse = startsWithDetails
        writer.metadata = metadata
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Self.sampleRate, AVNumberOfChannelsKey: 1,
        ])
        writer.add(audio)
        let titles = try appleChapters.isEmpty ? nil : makeTitleTrack(for: audio)
        if let titles { writer.add(titles) }

        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        var samples = try [(audio, (0 ..< seconds).map(silence))]
        if let titles {
            let ends = appleChapters.dropFirst().map(\.start) + [TimeInterval(seconds)]
            samples.append((titles, try zip(appleChapters, ends).map { chapter, end in
                try sample(of: chapter.title, from: chapter.start, to: end, format: titles.sourceFormatHint)
            }))
        }
        try await append(samples, to: writer)
        await writer.finishWriting()
        if let error = writer.error { throw error }

        if !neroChapters.isEmpty {
            try Data(contentsOf: file).addingToUserData(neroBox(neroChapters)).write(to: file)
        }
    }

    private static let sampleRate = 8000

    private var metadata: [AVMetadataItem] {
        let texts: [(AVMetadataIdentifier, String?)] = [
            (.iTunesMetadataSongName, title), (.iTunesMetadataAlbum, album), (.iTunesMetadataArtist, artist),
        ]
        var items: [AVMetadataItem] = texts.compactMap { identifier, text in
            guard let text else { return nil }
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = text as NSString
            return item
        }
        if let cover {
            let item = AVMutableMetadataItem()
            item.identifier = .iTunesMetadataCoverArt
            item.value = cover as NSData
            item.dataType = kCMMetadataBaseDataType_PNG as String
            items.append(item)
        }
        return items
    }

    /// The writer takes a bit of each track in turn, and waits for the other one.
    private func append(_ samples: [(input: AVAssetWriterInput, samples: [CMSampleBuffer])], to writer: AVAssetWriter) async throws {
        var left = samples
        while !left.isEmpty, writer.status == .writing {
            for (index, track) in left.enumerated() {
                let count = track.samples.prefix { track.input.isReadyForMoreMediaData && track.input.append($0) }.count
                left[index].samples.removeFirst(count)
                if left[index].samples.isEmpty { track.input.markAsFinished() }
            }
            left.removeAll(where: \.samples.isEmpty)
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    private func silence(at second: Int) throws -> CMSampleBuffer {
        let format = try CMAudioFormatDescription(
            audioStreamBasicDescription: AudioStreamBasicDescription(
                mSampleRate: Double(Self.sampleRate), mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
                mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
            )
        )
        return try CMSampleBuffer(
            dataBuffer: buffer(Data(count: Self.sampleRate * 2)),
            formatDescription: format,
            numSamples: Self.sampleRate,
            presentationTimeStamp: CMTime(value: CMTimeValue(second), timescale: 1),
            packetDescriptions: []
        )
    }

    // MARK: - Titles

    private func makeTitleTrack(for audio: AVAssetWriterInput) throws -> AVAssetWriterInput {
        // How to draw the text. Nobody does, but the format wants it.
        let style = box(
            "tx3g",
            Data(count: 7), Data([1]), Data(count: 10), Data(count: 12), Data([0, 1, 0, 12, 255, 255, 255, 255]),
            box("ftab", Data([0, 1, 0, 1, 5]), Data("Arial".utf8))
        )
        var format: CMFormatDescription?
        let status = style.withUnsafeBytes { bytes in
            CMTextFormatDescriptionCreateFromBigEndianTextDescriptionData(
                allocator: nil,
                bigEndianTextDescriptionData: bytes.baseAddress!.assumingMemoryBound(to: UInt8.self),
                size: style.count, flavor: nil, mediaType: kCMMediaType_Text, formatDescriptionOut: &format
            )
        }
        guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        let titles = AVAssetWriterInput(mediaType: .text, outputSettings: nil, sourceFormatHint: format)
        titles.marksOutputTrackAsEnabled = false
        titles.languageCode = "eng"
        audio.addTrackAssociation(withTrackOf: titles, type: AVAssetTrack.AssociationType.chapterList.rawValue)
        return titles
    }

    private func sample(of title: String, from start: TimeInterval, to end: TimeInterval, format: CMFormatDescription?) throws -> CMSampleBuffer {
        let text = Data(title.utf8)
        let data = bigEndian(UInt16(text.count)) + text
        let timing = CMSampleTimingInfo(
            duration: CMTime(seconds: end - start, preferredTimescale: 1000),
            presentationTimeStamp: CMTime(seconds: start, preferredTimescale: 1000),
            decodeTimeStamp: .invalid
        )
        return try CMSampleBuffer(
            dataBuffer: buffer(data), formatDescription: format, numSamples: 1,
            sampleTimings: [timing], sampleSizes: [data.count]
        )
    }

    private func buffer(_ data: Data) throws -> CMBlockBuffer {
        let buffer = try CMBlockBuffer(length: data.count)
        try data.withUnsafeBytes { try buffer.replaceDataBytes(with: $0) }
        return buffer
    }
}
