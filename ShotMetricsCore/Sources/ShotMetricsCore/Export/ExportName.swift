import Foundation

/// A file name from what the user typed.
public enum ExportName {
    public static func make(from parts: [String]) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines)
        let words = parts
            .flatMap { $0.components(separatedBy: forbidden) }
            .flatMap { $0.components(separatedBy: .whitespaces) }
            // A leading dot hides the file, and two of them mean another folder.
            .map { String($0.drop { $0 == "." }) }
            .filter { !$0.isEmpty }
        var name = words.joined(separator: " ")
        // The file system counts bytes, and leaves 255 for the name with its ending.
        while name.utf8.count > 200 { name.removeLast() }
        return name.isEmpty ? "ShotMetrics" : name
    }
}
