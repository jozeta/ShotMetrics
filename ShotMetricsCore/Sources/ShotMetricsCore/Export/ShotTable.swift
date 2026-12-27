import Foundation

/// The shots of a run as a table for a spreadsheet.
public enum ShotTable {
    /// Always with a decimal point and commas between the cells, so that any program can read it.
    public static func csv(for run: OverlayRun) -> String {
        let header = ["Shooter", "Stage or drill", "Date", "Division", "Shot", "Time", "Split", "Score"].map(cell)
        let rows = run.shots.map { shot in
            [cell(run.names.shooter), cell(run.names.drill), cell(run.names.date), cell(run.division?.rawValue ?? ""),
             "\(shot.number)", shot.time.text(), shot.split.text(), cell(shot.score?.table ?? "")]
        }
        return ([header] + rows).map { $0.joined(separator: ",") + "\r\n" }.joined()
    }

    /// Text that is safe to open in a spreadsheet. Always in quotes, so that nothing in it can end the cell.
    ///
    /// Works on Unicode scalars. A sign and a combining mark after it are one `Character`, which would hide the sign.
    static func cell(_ text: String) -> String {
        // Some programs skip what can't be seen before they look for a formula.
        let first = text.unicodeScalars.first { scalar in
            let properties = scalar.properties
            return !properties.isWhitespace && properties.generalCategory != .control && properties.generalCategory != .format
        }
        var cell = String.UnicodeScalarView()
        cell.append("\"")
        if let first, ["=", "+", "-", "@"].contains(first) { cell.append("'") }
        for scalar in text.unicodeScalars {
            if scalar == "\"" { cell.append(scalar) }
            cell.append(scalar)
        }
        cell.append("\"")
        return String(cell)
    }
}

extension ShotScore {
    /// Words where the letters could be read as a formula.
    fileprivate var table: String {
        switch self {
        case .steel: "Steel"
        case .extra: "Extra"
        default: letters
        }
    }
}
