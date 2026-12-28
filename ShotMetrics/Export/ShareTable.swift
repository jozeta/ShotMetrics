import SwiftUI

/// Shares a table, for a spreadsheet.
struct ShareTable<Table: Transferable>: View {
    let table: Table
    let name: String
    let title: LocalizedStringKey

    var body: some View {
        ShareLink(item: table, preview: SharePreview(name)) { Label(title, systemImage: "tablecells") }
    }
}
