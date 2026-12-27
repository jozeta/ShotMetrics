import SwiftUI

extension View {
    /// Refuses a change that makes the text longer than there is room for, and says so. A huge paste by mistake is never laid
    /// out, which would stop the app for a while.
    func limited(_ text: Binding<String>, to longest: Int) -> some View {
        modifier(LimitedText(text: text, longest: longest))
    }
}

private struct LimitedText: ViewModifier {
    @Binding var text: String
    let longest: Int
    @State private var isTooLong = false

    func body(content: Content) -> some View {
        content
            .onChange(of: text) { old, new in
                // Counting stops at the limit, however long the text is.
                guard new.index(new.startIndex, offsetBy: longest + 1, limitedBy: new.endIndex) != nil else { return }
                text = String(old.prefix(longest))
                isTooLong = true
            }
            .alert("That text is too long", isPresented: $isTooLong) {
                Button("OK") {}
            } message: { Text("There is room for \(longest) characters. The last change was left out.") }
    }
}
