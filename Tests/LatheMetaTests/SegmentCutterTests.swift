import AVFoundation
import Foundation
import LatheCore
import LatheFixtures
import Testing

@testable import LatheMeta

/// Cutting a disc-style file into episodes: passthrough, every track kept,
/// tags written, nothing left half done.
@Suite("Segment cutter", .serialized)
struct SegmentCutterTests {

    private let cutter = SegmentCutter()

    private func source(_ name: String, seconds: Double = 12) async throws -> URL {
        try await FixtureLibrary.shared.movie(
            named: name, seconds: seconds, audio: .tone(hertz: 440, amplitude: 0.3))
    }

    private func directory(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("a file is cut into pieces of about the asked lengths, each tagged and playable")
    func cutsAndTags() async throws {
        let file = try await source("cut-source.mov")
        let out = try directory("cut-out")
        defer { try? FileManager.default.removeItem(at: out) }

        var first = MediaMetadata()
        first.title = "Pilot"
        first.kind = .tvShow
        first.show = ShowInfo(seriesName: "A Show", seasonNumber: 1, episodeNumber: 1)
        var second = MediaMetadata()
        second.title = "Second"
        second.kind = .tvShow
        second.show = ShowInfo(seriesName: "A Show", seasonNumber: 1, episodeNumber: 2)

        let results = try await cutter.cut(
            file,
            into: [
                CutSegment(start: 0, end: 6, fileName: "S01E01 - Pilot.mov", metadata: first),
                CutSegment(start: 6, end: 12, fileName: "S01E02 - Second.mov", metadata: second),
            ],
            directory: out)

        #expect(results.count == 2)
        for result in results {
            #expect(FileManager.default.fileExists(atPath: result.output.path))
            #expect(abs(result.duration - 6) < 2.5, "\(result.segment.fileName) is \(result.duration) s long")
            let asset = AVURLAsset(url: result.output)
            #expect(try await asset.load(.isPlayable))
            #expect(try await asset.loadTracks(withMediaType: .audio).count == 1, "the audio track is kept")
            #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
        }
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: out.path).filter { $0.hasPrefix(".") }
        #expect(leftovers.isEmpty, "scratch files are removed: \(leftovers)")
    }

    @Test("ids and tags on an MP4 piece read back")
    func tagsReadBack() async throws {
        let mov = try await source("cut-source-mp4.mov")
        // An .mp4 source, by way of the metadata writer's export.
        let mp4Dir = try directory("cut-mp4-src")
        defer { try? FileManager.default.removeItem(at: mp4Dir) }
        let mp4 = mp4Dir.appendingPathComponent("disc.mp4")
        _ = try await MetadataWriter().write(MediaMetadata(title: "disc"), to: mov, writingTo: mp4)
        let out = try directory("cut-out-mp4")
        defer { try? FileManager.default.removeItem(at: out) }

        var meta = MediaMetadata()
        meta.title = "Episode"
        meta.identifiers = ["tmdb": "1001"]
        let results = try await cutter.cut(
            mp4, into: [CutSegment(start: 0, end: 5, fileName: "ep", metadata: meta)], directory: out)
        let read = try await MetadataReader().read(try #require(results.first).output)
        #expect(read.title == "Episode")
        #expect(read.identifiers["tmdb"] == "1001")
        #expect(results[0].output.pathExtension == "mp4", "a name with no extension takes the container's")
    }

    @Test("a bad plan is refused before anything is written")
    func refusesBadPlans() async throws {
        let file = try await source("cut-source-bad.mov")
        let out = try directory("cut-out-bad")
        defer { try? FileManager.default.removeItem(at: out) }

        await #expect(throws: LatheError.self) {
            _ = try await cutter.cut(
                file, into: [CutSegment(start: 0, end: 7, fileName: "a.mov"), CutSegment(start: 6, end: 12, fileName: "b.mov")],
                directory: out)
        }
        await #expect(throws: LatheError.self) {
            _ = try await cutter.cut(file, into: [CutSegment(start: 0, end: 99, fileName: "a.mov")], directory: out)
        }
        await #expect(throws: LatheError.self) {
            _ = try await cutter.cut(
                file, into: [CutSegment(start: 0, end: 3, fileName: "a.mov"), CutSegment(start: 3, end: 6, fileName: "A.mov")],
                directory: out)
        }
        await #expect(throws: LatheError.self) {
            _ = try await cutter.cut(file, into: [CutSegment(start: 0, end: 3, fileName: "../escape.mov")], directory: out)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: out.path).isEmpty)
    }

    @Test("it will not overwrite an existing file, and a failure removes the pieces already cut")
    func noOverwriteAndNoHalfSets() async throws {
        let file = try await source("cut-source-clash.mov")
        let out = try directory("cut-out-clash")
        defer { try? FileManager.default.removeItem(at: out) }
        try Data("mine".utf8).write(to: out.appendingPathComponent("b.mov"))

        await #expect(throws: LatheError.self) {
            _ = try await cutter.cut(
                file, into: [CutSegment(start: 0, end: 4, fileName: "a.mov"), CutSegment(start: 4, end: 8, fileName: "b.mov")],
                directory: out)
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: out.path).sorted()
        #expect(names == ["b.mov"], "the first piece is removed when the set fails, the user's file stays: \(names)")
        #expect(try Data(contentsOf: out.appendingPathComponent("b.mov")) == Data("mine".utf8))
    }

    @Test("Matroska is refused with a clear reason")
    func refusesMKV() async throws {
        let dir = try directory("cut-mkv")
        defer { try? FileManager.default.removeItem(at: dir) }
        let mkv = dir.appendingPathComponent("disc.mkv")
        try Data(repeating: 0, count: 64).write(to: mkv)
        await #expect(throws: LatheError.self) {
            _ = try await cutter.cut(mkv, into: [CutSegment(start: 0, end: 1, fileName: "a")], directory: dir)
        }
    }
}
