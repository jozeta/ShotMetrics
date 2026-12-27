import Foundation

/// The shots of a run as a table for a spreadsheet.
public enum ShotTable {
    /// Always with a decimal point and commas between the cells, so that any program can read it.
    public static func csv(for run: OverlayRun) -> String {
        let header = ["Shooter", "Stage or drill", "Date", "Division", "Shot", "Time", "Split", "Score"]
        let rows = run.shots.map { shot in
            [cell(run.names.shooter), cell(run.names.drill), cell(run.names.date), cell(run.division?.rawValue ?? ""),
             "\(shot.number)", shot.time.text(), shot.split.text(), shot.score?.table ?? ""]
        }
        return ([header] + rows).map { $0.joined(separator: ",") + "\r\n" }.joined()
    }

    /// Text from the user, safe to open in a spreadsheet.
    static func cell(_ text: String) -> String {
        var cell = text
        // Some programs skip spaces and tabs before they look for a formula.
        if let first = text.first(where: { !$0.isWhitespace }), "=+-@".contains(first) { cell = "'" + cell }
        guard cell.contains(where: { ",\"\n\r\r\n".contains($0) }) else { return cell }
        return "\"" + cell.replacing("\"", with: "\"\"") + "\""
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
