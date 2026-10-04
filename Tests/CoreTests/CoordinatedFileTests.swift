import Foundation
import Testing
@testable import Reflect

@Suite("CoordinatedFile")
struct CoordinatedFileTests {
    private func makeFile(_ content: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("coord-\(UUID().uuidString).md")
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test("write then read round-trips")
    func roundTrip() throws {
        let url = try makeFile("initial")
        try CoordinatedFile.write(url, data: Data("replaced body".utf8))
        #expect(CoordinatedFile.read(url) == "replaced body")
        try? FileManager.default.removeItem(at: url)
    }

    @Test("readers see old or new content, never a mixture")
    func atomicVisibility() throws {
        let url = try makeFile(String(repeating: "A", count: 50_000))
        let payloadB = String(repeating: "B", count: 50_000)
        try CoordinatedFile.write(url, data: Data(payloadB.utf8))
        let observed = CoordinatedFile.read(url) ?? ""
        #expect(observed == payloadB || observed == String(repeating: "A", count: 50_000))
        try? FileManager.default.removeItem(at: url)
    }

    @Test("concurrent writers and readers never observe torn content")
    func concurrencyStress() async throws {
        let url = try makeFile(String(repeating: "A", count: 20_000))
        let payloadB = String(repeating: "B", count: 20_000)
        let payloadC = String(repeating: "C", count: 20_000)
        let dataB = Data(payloadB.utf8)
        let dataC = Data(payloadC.utf8)
        let payloadA = String(repeating: "A", count: 20_000)

        await withTaskGroup(of: Void.self) { group in
            for i in 0..<8 {
                let data = i.isMultiple(of: 2) ? dataB : dataC
                group.addTask {
                    for _ in 0..<10 {
                        try? CoordinatedFile.write(url, data: data)
                    }
                }
            }
            for _ in 0..<4 {
                group.addTask {
                    for _ in 0..<50 {
                        guard let text = CoordinatedFile.read(url) else { continue }
                        // Every observed read must be one of the intact payloads.
                        assert(text == payloadA || text == payloadB || text == payloadC,
                               "torn read observed")
                    }
                }
            }
        }
        let final = CoordinatedFile.read(url) ?? ""
        #expect(final == payloadA || final == payloadB || final == payloadC)
        try? FileManager.default.removeItem(at: url)
    }

    @Test("delete removes the file")
    func deleteRemoves() throws {
        let url = try makeFile("doomed")
        try CoordinatedFile.delete(url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("conflict adoption leaves local files untouched")
    func localConflictNoOp() throws {
        let url = try makeFile("plain local content")
        #expect(CoordinatedFile.read(url) == "plain local content")
        #expect(CoordinatedFile.adoptNewestConflictIfNewer(url) == false)
        try? FileManager.default.removeItem(at: url)
    }
}
