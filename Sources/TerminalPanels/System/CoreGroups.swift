import SystemProbe

enum CoreGroups {
    static func runs(_ kinds: [CoreKind]) -> [(kind: CoreKind, count: Int)] {
        kinds.reduce(into: []) { runs, kind in
            if let last = runs.last, last.kind == kind {
                runs[runs.count - 1].count += 1
            } else {
                runs.append((kind, 1))
            }
        }
    }

    static func groupStarts(_ kinds: [CoreKind]) -> Set<Int> {
        var starts = Set<Int>()
        var index = 0
        for run in runs(kinds) {
            if index > 0 { starts.insert(index) }
            index += run.count
        }
        return starts
    }
}
