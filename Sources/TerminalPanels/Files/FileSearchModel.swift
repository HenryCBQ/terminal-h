import Foundation
import SystemProbe
import TerminalCore

struct FileSearchModel {
    static let resultLimit = 200
    static let folderHintLength = 28

    private struct Candidate {
        let file: IndexedFile
        let name: FuzzyText
        let path: FuzzyText
    }

    private let candidates: [Candidate]
    let isComplete: Bool

    init(_ snapshot: FileSearchSnapshot) {
        candidates = snapshot.files.map {
            Candidate(file: $0, name: FuzzyText($0.name), path: FuzzyText($0.relativePath))
        }
        isComplete = snapshot.isComplete
    }

    var count: Int { candidates.count }

    func results(for query: String, limit: Int = resultLimit, isCancelled: () -> Bool = { false }) -> [IndexedFile] {
        let words = FuzzyMatcher.words(of: query)
        guard !words.isEmpty else { return [] }
        var scored: [(score: Int, file: IndexedFile)] = []
        for (index, candidate) in candidates.enumerated() {
            if index.isMultiple(of: 4096), isCancelled() { return [] }
            guard let pathScore = FuzzyMatcher.score(words: words, in: candidate.path) else { continue }
            let nameScore = FuzzyMatcher.score(words: words, in: candidate.name).map { $0 * 2 } ?? 0
            scored.append((pathScore + nameScore, candidate.file))
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.file.relativePath.count != rhs.file.relativePath.count {
                return lhs.file.relativePath.count < rhs.file.relativePath.count
            }
            return lhs.file.relativePath < rhs.file.relativePath
        }
        return scored.prefix(limit).map(\.file)
    }

    static func folderHint(for file: IndexedFile) -> String {
        let folder = file.folder
        guard folder.count > folderHintLength else { return folder }
        return "…" + folder.suffix(folderHintLength - 1)
    }
}
