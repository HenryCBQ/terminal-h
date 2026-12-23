import Foundation

enum XLSXDateKind: Equatable, Sendable {
    case date
    case time
    case elapsed
}

enum XLSXDateFormat {
    private static let timeFormats: Set<Int> = [18, 19, 20, 21, 45, 47]
    private static let elapsedFormat = 46
    private static let dateFormats: Set<Int> = [14, 15, 16, 17, 22]

    static func kind(formatID: Int, customCode: String?) -> XLSXDateKind? {
        if let customCode { return kind(ofCode: customCode) }
        if dateFormats.contains(formatID) { return .date }
        if timeFormats.contains(formatID) { return .time }
        return formatID == elapsedFormat ? .elapsed : nil
    }

    static func kind(ofCode code: String) -> XLSXDateKind? {
        var insideQuotes = false
        var bracket: String?
        var skipNext = false
        var letters = Set<Character>()
        for character in code.lowercased() {
            if skipNext {
                skipNext = false
            } else if insideQuotes {
                insideQuotes = character != "\""
            } else if let content = bracket {
                if character != "]" {
                    bracket = content + String(character)
                    continue
                }
                if let first = content.first, "hms".contains(first), content.allSatisfy({ $0 == first }) {
                    return .elapsed
                }
                bracket = nil
            } else {
                switch character {
                case "\"": insideQuotes = true
                case "[": bracket = ""
                case "\\", "_", "*": skipNext = true
                case "d", "m", "y", "h", "s": letters.insert(character)
                default: break
                }
            }
        }
        if letters.contains("d") || letters.contains("y") || letters == ["m"] { return .date }
        return letters.contains("h") || letters.contains("m") ? .time : nil
    }

    static func format(serial: Double, date1904: Bool, kind: XLSXDateKind = .date) -> String? {
        guard serial.isFinite, serial >= 0, serial < 2_958_466 else { return nil }
        var wholeDays = Int(serial.rounded(.down))
        var minutes = Int(((serial - Double(wholeDays)) * 1440).rounded())
        if minutes >= 1440 {
            wholeDays += 1
            minutes -= 1440
        }
        if kind == .elapsed {
            let total = wholeDays * 1440 + minutes
            return String(format: "%d:%02d", total / 60, total % 60)
        }
        let hasTime = minutes > 0
        let time = String(format: "%02d:%02d", minutes / 60, minutes % 60)
        if kind == .time { return time }
        if !date1904 && wholeDays == 0 {
            return hasTime ? time : "1900-01-00"
        }
        let date = date1904 ? dateString(forDaysSinceUnixEpoch: wholeDays - 24107) : excel1900Date(wholeDays)
        return hasTime ? "\(date) \(time)" : date
    }

    private static func excel1900Date(_ serial: Int) -> String {
        if serial == 60 { return "1900-02-29" }
        let offset = serial < 60 ? -25568 : -25569
        return dateString(forDaysSinceUnixEpoch: serial + offset)
    }

    static func dateString(forDaysSinceUnixEpoch days: Int) -> String {
        let shifted = days + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthIndex = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * monthIndex + 2) / 5 + 1
        let month = monthIndex < 10 ? monthIndex + 3 : monthIndex - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}
