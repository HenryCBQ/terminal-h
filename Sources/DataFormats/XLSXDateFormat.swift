import Foundation

enum XLSXDateFormat {
    static let builtinDateFormats: Set<Int> = Set(14...22).union(45...47)
    private static let dateLetters: Set<Character> = ["d", "m", "y", "h"]

    static func isDate(formatID: Int, customCode: String?) -> Bool {
        if let customCode {
            return isDateCode(customCode)
        }
        return builtinDateFormats.contains(formatID)
    }

    static func isDateCode(_ code: String) -> Bool {
        var insideQuotes = false
        var insideBrackets = false
        var skipNext = false
        for character in code {
            if skipNext {
                skipNext = false
                continue
            }
            if insideQuotes {
                if character == "\"" { insideQuotes = false }
                continue
            }
            if insideBrackets {
                if character == "]" { insideBrackets = false }
                continue
            }
            switch character {
            case "\"": insideQuotes = true
            case "[": insideBrackets = true
            case "\\", "_", "*": skipNext = true
            default:
                if dateLetters.contains(Character(character.lowercased())) { return true }
            }
        }
        return false
    }

    static func format(serial: Double, date1904: Bool) -> String? {
        guard serial.isFinite, serial >= 0, serial < 2_958_466 else { return nil }
        var wholeDays = Int(serial.rounded(.down))
        var minutes = Int(((serial - Double(wholeDays)) * 1440).rounded())
        if minutes >= 1440 {
            wholeDays += 1
            minutes -= 1440
        }
        let hasTime = minutes > 0
        let time = String(format: "%02d:%02d", minutes / 60, minutes % 60)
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
