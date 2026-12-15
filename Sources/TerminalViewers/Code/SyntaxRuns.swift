import Foundation
import TerminalCore

struct SyntaxRuns: Equatable {
    struct Run: Equatable {
        var start: Int
        var end: Int
        var kind: TokenKind?
    }

    private(set) var runs: [Run] = []
    private(set) var length: Int

    init(length: Int) {
        self.length = max(0, length)
        if self.length > 0 { runs = [Run(start: 0, end: self.length, kind: nil)] }
    }

    init(tokens: [SyntaxToken], length: Int) {
        self.length = max(0, length)
        for token in tokens {
            paint(max(0, token.range.lowerBound), min(self.length, token.range.upperBound), token.kind)
        }
        if let last = runs.last?.end, last < self.length {
            append(Run(start: last, end: self.length, kind: nil))
        } else if runs.isEmpty && self.length > 0 {
            runs = [Run(start: 0, end: self.length, kind: nil)]
        }
    }

    func run(containing offset: Int) -> Run? {
        var low = 0
        var high = runs.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let candidate = runs[middle]
            if offset < candidate.start {
                high = middle - 1
            } else if offset >= candidate.end {
                low = middle + 1
            } else {
                return candidate
            }
        }
        return nil
    }

    static func differences(from old: SyntaxRuns, to new: SyntaxRuns) -> [Run] {
        guard old.length == new.length else { return new.runs }
        var changes: [Run] = []
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < old.runs.count && newIndex < new.runs.count {
            let before = old.runs[oldIndex]
            let after = new.runs[newIndex]
            let start = max(before.start, after.start)
            let end = min(before.end, after.end)
            if end > start && before.kind != after.kind {
                if var last = changes.last, last.end == start, last.kind == after.kind {
                    last.end = end
                    changes[changes.count - 1] = last
                } else {
                    changes.append(Run(start: start, end: end, kind: after.kind))
                }
            }
            if before.end <= after.end { oldIndex += 1 }
            if after.end <= before.end { newIndex += 1 }
        }
        return changes
    }

    mutating func splice(replacingOld oldRange: Range<Int>, with replacement: SyntaxRuns) {
        let delta = replacement.length - oldRange.count
        let lower = runs.firstIndex { $0.end > oldRange.lowerBound } ?? runs.count
        let upper = runs[lower...].firstIndex { $0.start >= oldRange.upperBound } ?? runs.count
        var middle: [Run] = []
        if lower < runs.count, runs[lower].start < oldRange.lowerBound {
            middle.append(Run(start: runs[lower].start, end: oldRange.lowerBound, kind: runs[lower].kind))
        }
        middle += replacement.runs.map {
            Run(start: $0.start + oldRange.lowerBound, end: $0.end + oldRange.lowerBound, kind: $0.kind)
        }
        if upper > lower, runs[upper - 1].end > oldRange.upperBound {
            let trailing = runs[upper - 1]
            middle.append(Run(start: oldRange.upperBound + delta, end: trailing.end + delta, kind: trailing.kind))
        }
        runs.replaceSubrange(lower..<upper, with: middle)
        let tail = lower + middle.count
        if delta != 0 {
            runs.withUnsafeMutableBufferPointer { buffer in
                for index in tail..<buffer.count {
                    buffer[index].start += delta
                    buffer[index].end += delta
                }
            }
        }
        length += delta
        coalesce(around: lower, through: tail)
    }

    private mutating func coalesce(around lower: Int, through tail: Int) {
        var index = max(1, lower)
        var end = min(runs.count, tail + 1)
        while index < end {
            if runs[index - 1].kind == runs[index].kind, runs[index - 1].end == runs[index].start {
                runs[index - 1].end = runs[index].end
                runs.remove(at: index)
                end -= 1
            } else {
                index += 1
            }
        }
    }

    private mutating func paint(_ start: Int, _ end: Int, _ kind: TokenKind?) {
        guard end > start else { return }
        var displaced: [Run] = []
        while let last = runs.last, last.end > start {
            runs.removeLast()
            if last.start < start {
                runs.append(Run(start: last.start, end: start, kind: last.kind))
                displaced.append(Run(start: start, end: last.end, kind: last.kind))
                break
            }
            displaced.append(last)
        }
        let tailEnd = runs.last?.end ?? 0
        if tailEnd < start { append(Run(start: tailEnd, end: start, kind: nil)) }
        append(Run(start: start, end: end, kind: kind))
        for run in displaced.reversed() where run.end > end {
            append(Run(start: max(run.start, end), end: run.end, kind: run.kind))
        }
    }

    private mutating func append(_ run: Run) {
        if var last = runs.last, last.end == run.start, last.kind == run.kind {
            last.end = run.end
            runs[runs.count - 1] = last
        } else {
            runs.append(run)
        }
    }
}
