import CoreTransferable
import UniformTypeIdentifiers

/// The shots of two runs next to each other, for a spreadsheet.
struct ComparisonTableFile: Transferable {
    let csv: String
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.csv.utf8) }.suggestedFileName { "\($0.name).csv" }
    }
}
