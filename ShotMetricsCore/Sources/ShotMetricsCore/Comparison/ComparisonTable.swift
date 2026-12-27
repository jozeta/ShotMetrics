/// Two runs as a table for a spreadsheet, shot by shot.
public enum ComparisonTable {
    public static func csv(first: OverlayRun, second: OverlayRun, gaps: ShotGaps) -> String {
        let decimal = first.decimalSeparator
        let delimiter = decimal == "," ? ";" : ","
        func columns(_ run: OverlayRun, _ side: RunSide) -> [String] {
            let name = run.names.label.allSatisfy(\.isWhitespace) ? side.letter : "\(run.names.label) (\(side.letter))"
            return ["shot", "time", "split", "score"].map { "\(name) \($0)" }
        }
        func cells(_ shot: OverlayRun.TimedShot?) -> [String] {
            guard let shot else { return ["", "", "", ShotTable.cell("")] }
            return ["\(shot.number)", shot.time.text(decimalSeparator: decimal), shot.split.text(decimalSeparator: decimal),
                    ShotTable.cell(shot.score?.table ?? "")]
        }
        func cells(_ lead: Lead?) -> [String] {
            [lead?.time.text(decimalSeparator: decimal) ?? "", ShotTable.cell(lead?.side?.letter ?? "")]
        }
        let header = (["Row"] + columns(first, .first) + columns(second, .second)
            + ["Difference", "Faster", "Lead", "Leader"]).map(ShotTable.cell)
        let rows = ShotPairing(first: first, second: second, gaps: gaps).rows.enumerated().map { index, row in
            ["\(index + 1)"] + cells(row.first) + cells(row.second) + cells(row.difference) + cells(row.lead)
        }
        // The mark at the start tells Excel that the text is UTF-8.
        return "\u{FEFF}" + ([header] + rows).map { $0.joined(separator: delimiter) + "\r\n" }.joined()
    }
}
