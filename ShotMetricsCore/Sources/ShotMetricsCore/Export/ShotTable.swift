import Foundation

/// The shots of a run as a table for a spreadsheet.
public enum ShotTable {
    /// Written the way the spreadsheet on the same phone or computer expects: semicolons between the cells where
    /// numbers have a decimal comma, and commas where they have a decimal point.
    ///
    /// - Parameter withDate: tells when the run was filmed, which is only for those who the user wants to know it.
    public static func csv(for run: OverlayRun, withDate: Bool) -> String {
        let decimal = run.decimalSeparator
        let delimiter = decimal == "," ? ";" : ","
        /// The date is the third cell, where there is one.
        func row(_ cells: [String], date: String) -> [String] { cells.prefix(2) + (withDate ? [cell(date)] : []) + cells.dropFirst(2) }

        let header = row(["Shooter", "Stage or drill", "Division", "Shot", "Time", "Split", "Score"].map(cell), date: "Date")
        let rows = run.shots.map { shot in
            row([
                cell(run.names.shooter), cell(run.names.drill), cell(run.division?.rawValue ?? ""), "\(shot.number)",
                shot.time.text(decimalSeparator: decimal), shot.split.text(decimalSeparator: decimal), cell(shot.score?.table ?? "")
            ], date: run.names.date)
        }
        // The mark at the start tells Excel that the text is UTF-8. Without it, å, ä and ö come out wrong.
        return "\u{FEFF}" + ([header] + rows).map { $0.joined(separator: delimiter) + "\r\n" }.joined()
    }

    /// Text that is safe to open in a spreadsheet: in quotes, and with an apostrophe before every sign that would
    /// start a formula, also after a delimiter, in case the spreadsheet splits the text there.
    ///
    /// Works on Unicode scalars. A sign and a combining mark after it are one `Character`, which would hide the sign.
    static func cell(_ text: String) -> String {
        var cell = String.UnicodeScalarView("\"".unicodeScalars)
        var isAtStart = true
        for scalar in text.unicodeScalars {
            if isDelimiter(scalar) {
                isAtStart = true
            } else if !isSkipped(scalar) {
                if isAtStart, ["=", "+", "-", "@"].contains(scalar) { cell.append("'") }
                isAtStart = false
            }
            if scalar == "\"" { cell.append(scalar) }
            cell.append(scalar)
        }
        cell.append("\"")
        return String(cell)
    }

    /// What some spreadsheet could split a text on. Asked first, because tabs and line breaks are also white space.
    private static func isDelimiter(_ scalar: Unicode.Scalar) -> Bool {
        [";", ",", "\t"].contains(scalar) || CharacterSet.newlines.contains(scalar)
    }

    /// Some programs skip what can't be seen before they look for a formula, and quotes when they split a text.
    private static func isSkipped(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        return scalar == "\"" || properties.isWhitespace || [.control, .format].contains(properties.generalCategory)
    }
}

extension ShotScore {
    /// Words where the letters could be read as a formula.
    var table: String {
        switch self {
        case .steel: "Steel"
        case .extra: "Extra"
        case .retry: "Retry"
        default: letters
        }
    }
}
