/// How high a video is on a screen that also has tools below it.
public enum PreviewHeight {
    /// Of the screen, for a video that could be higher.
    private static let largestPart = 0.64
    private static let lowest = 120.0

    /// - Parameters:
    ///   - ratio: the width of the video divided by its height.
    ///   - tools: what is always left below the video.
    ///   - margin: room above and below the picture, for what reaches outside it.
    public static func points(ratio: Double, width: Double, screen: Double, tools: Double, margin: Double = 0) -> Double {
        let most = max(min(screen * largestPart, screen - tools), lowest)
        // The sizes are not known the first time.
        guard ratio > 0, width > 0 else { return most }
        // Higher than this would only be black above and below the picture.
        return max(min(width / ratio + 2 * margin, most), lowest)
    }
}
