#if canImport(AVFoundation)
    import AVFoundation
    import Foundation
    import LatheCore

    /// One piece to cut out of a longer file: where it starts and ends, what it
    /// is called, and the tags it carries.
    public struct CutSegment: Sendable, Equatable {
        /// Seconds from the start of the source.
        public var start: TimeInterval
        public var end: TimeInterval
        /// File name for the piece, extension included or not; the container's
        /// own extension is used when it has none.
        public var fileName: String
        public var metadata: MediaMetadata

        public init(start: TimeInterval, end: TimeInterval, fileName: String, metadata: MediaMetadata = MediaMetadata()) {
            self.start = start
            self.end = end
            self.fileName = fileName
            self.metadata = metadata
        }
    }

    public struct CutResult: Sendable, Equatable {
        public var segment: CutSegment
        public var output: URL
        /// Length of the piece that was written.
        public var duration: TimeInterval
        /// How far the written length differs from the one asked for. A
        /// passthrough cut can only begin on a sync sample, so a piece may come
        /// out a little long; a large number means the source has few sync
        /// samples and the cut points are loose.
        public var drift: TimeInterval { duration - (segment.end - segment.start) }

        public init(segment: CutSegment, output: URL, duration: TimeInterval) {
            self.segment = segment
            self.output = output
            self.duration = duration
        }
    }

    /// Cuts a long file into pieces without re-encoding, keeping every track the
    /// source has — all audio languages, surround, subtitles — and writes each
    /// piece's tags. Built for a season-disc backup that holds several episodes
    /// in one MP4 / M4V / MOV.
    ///
    /// ## What it does and does not do
    ///
    /// The export is passthrough: samples are copied, not decoded, so quality is
    /// the source's and a piece costs seconds, not minutes. The price is that a
    /// cut can only start on a sync sample (a keyframe), so a piece may begin a
    /// moment earlier than asked; ``CutResult/drift`` reports it. Pieces are
    /// written for fast start (`moov` first) so they stream from a remote.
    ///
    /// It does not read Matroska, ISO, `VIDEO_TS` or `BDMV` (AVFoundation can't),
    /// and it does not remove copy protection; the source must already be a
    /// plain, readable file.
    public struct SegmentCutter: Sendable {

        public init() {}

        /// - Parameters:
        ///   - source: an MP4-family file AVFoundation can read.
        ///   - segments: the pieces, in any order; they may not overlap.
        ///   - directory: where the pieces are written. Existing files of the
        ///     same names are not overwritten.
        ///   - progress: called with (pieces done, pieces total).
        public func cut(
            _ source: URL,
            into segments: [CutSegment],
            directory: URL,
            progress: @Sendable (Int, Int) -> Void = { _, _ in }
        ) async throws -> [CutResult] {
            try MetaFiles.requireReadableFile(at: source)
            let ext = source.pathExtension.lowercased()
            guard ["mp4", "m4v", "mov", "qt"].contains(ext) else {
                throw LatheError.decodeUnavailable(
                    format: ".\(ext) can't be cut here: only MP4, M4V and MOV files are read")
            }
            try Self.validate(segments)

            let asset = AVURLAsset(url: source)
            let total = try await asset.load(.duration).seconds
            guard total.isFinite, total > 0 else {
                throw LatheError.invalidInput(reason: "the file has no readable duration")
            }
            for segment in segments where segment.end > total + 1 {
                throw LatheError.invalidInput(
                    reason: "\(segment.fileName) ends at \(Int(segment.end)) s but the file is \(Int(total)) s long")
            }

            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var results: [CutResult] = []
            do {
                for (index, segment) in segments.enumerated() {
                    results.append(try await cutOne(asset, source: source, segment: segment, directory: directory, ext: ext))
                    progress(index + 1, segments.count)
                }
            } catch {
                // A half-finished set would look like a finished one.
                for done in results { try? FileManager.default.removeItem(at: done.output) }
                throw error
            }
            return results
        }

        static func validate(_ segments: [CutSegment]) throws {
            guard !segments.isEmpty else { throw LatheError.invalidInput(reason: "no segments to cut") }
            let sorted = segments.sorted { $0.start < $1.start }
            for (index, segment) in sorted.enumerated() {
                guard segment.start >= 0, segment.end > segment.start else {
                    throw LatheError.invalidInput(reason: "\(segment.fileName) has an empty or negative range")
                }
                if index > 0, segment.start < sorted[index - 1].end - 0.001 {
                    throw LatheError.invalidInput(reason: "\(segment.fileName) overlaps \(sorted[index - 1].fileName)")
                }
            }
            let names = segments.map { $0.fileName.lowercased() }
            guard Set(names).count == names.count else {
                throw LatheError.invalidInput(reason: "two segments have the same file name")
            }
            for segment in segments
            where segment.fileName.contains("/") || segment.fileName.isEmpty || segment.fileName.hasPrefix(".") {
                throw LatheError.invalidInput(reason: "\"\(segment.fileName)\" is not a plain file name")
            }
        }

        private func cutOne(
            _ asset: AVURLAsset, source: URL, segment: CutSegment, directory: URL, ext: String
        ) async throws -> CutResult {
            let name = (segment.fileName as NSString).pathExtension.isEmpty
                ? segment.fileName + "." + ext : segment.fileName
            let destination = directory.appendingPathComponent(name)
            guard !FileManager.default.fileExists(atPath: destination.path) else {
                throw LatheError.invalidInput(reason: "\(name) already exists")
            }
            guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
                throw LatheError.encodeUnavailable(format: "passthrough export for \(source.lastPathComponent)")
            }
            let supported = session.supportedFileTypes
            let fileType: AVFileType = {
                let preferred: AVFileType = ext == "mov" || ext == "qt" ? .mov : (ext == "m4v" ? .m4v : .mp4)
                return supported.contains(preferred) ? preferred : (supported.first ?? .mp4)
            }()

            // Scratch beside the destination, so the final move is a rename.
            let scratch = directory.appendingPathComponent(".cut-\(UUID().uuidString).\(ext)")
            defer { try? FileManager.default.removeItem(at: scratch) }

            session.timeRange = CMTimeRange(
                start: CMTime(seconds: segment.start, preferredTimescale: 600),
                end: CMTime(seconds: segment.end, preferredTimescale: 600))
            session.shouldOptimizeForNetworkUse = true
            try Self.export(session, to: scratch, fileType: fileType)

            // Tags go in the finished piece, in place: only its moov is rewritten.
            if segment.metadata != MediaMetadata() {
                _ = try await MetadataWriter().writeInPlace(segment.metadata, at: scratch, fallback: .export)
            }
            let written = try await AVURLAsset(url: scratch).load(.duration).seconds
            try FileManager.default.moveItem(at: scratch, to: destination)
            return CutResult(segment: segment, output: destination, duration: written)
        }

        private final class SessionBox: @unchecked Sendable {
            let session: AVAssetExportSession
            init(_ session: AVAssetExportSession) { self.session = session }
        }

        private static func export(_ session: AVAssetExportSession, to url: URL, fileType: AVFileType) throws {
            let semaphore = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var failure: Error?
            session.outputURL = url
            session.outputFileType = fileType
            // The session is only read from its own completion handler.
            let box = SessionBox(session)
            session.exportAsynchronously {
                let finished = box.session
                if finished.status != .completed {
                    failure =
                        finished.error
                        ?? LatheError.encodingFailed(
                            stage: "segment-cut", code: nil,
                            reason: "the export ended in state \(finished.status.rawValue)")
                }
                semaphore.signal()
            }
            semaphore.wait()
            if let failure {
                throw LatheError.encodingFailed(
                    stage: "segment-cut", code: nil, reason: (failure as NSError).localizedDescription)
            }
        }
    }
#endif
