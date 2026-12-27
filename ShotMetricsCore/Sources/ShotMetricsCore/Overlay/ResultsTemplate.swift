import Foundation

extension OverlayTemplate {
    /// What is written on a picture of the result, which has the shape 4:5.
    public static func results(of run: OverlayRun, showsScores: Bool) -> OverlayTemplate {
        func element(_ kind: OverlayElement.Kind, _ side: OverlayStyle.Alignment, down: Double, size: Double) -> OverlayElement {
            var element = OverlayElement(kind: kind, placement: OverlayPlacement(x: side == .leading ? 0.06 : 0.94, y: down, size: size))
            element.anchor = side
            element.style.alignment = side
            return element
        }
        var drill = element(.drill, .leading, down: 0.07, size: 0.06)
        drill.style.weight = .bold
        var shooter = element(.shooter, .leading, down: 0.125, size: 0.042)
        shooter.style.weight = .regular
        let clock = element(.clock, .leading, down: 0.24, size: 0.17)
        var summary = element(.summary, .leading, down: 0.44, size: 0.042)
        summary.facts = [.shots, .bestSplit, .averageSplit, .slowestSplit, .firstShot]
        var hitFactor = element(.hitFactor, .leading, down: 0.62, size: 0.06)
        hitFactor.style.textColour = .lime
        let points = element(.points, .leading, down: 0.68, size: 0.05)
        let hits = element(.hitCounts, .leading, down: 0.74, size: 0.042)
        // Every shot has a row, so many shots make small rows. The list is the only thing that reaches that far down.
        let rows = Double(max(1, run.shots.count)), size = min(0.045, 0.78 * 1.25 / (rows * 1.25))
        var list = element(.splitList, .trailing, down: 0.17 + rows * size * 1.2 / 1.25 / 2, size: size)
        list.maximumLines = max(1, run.shots.count)
        list.isFeed = false
        list.hasScore = showsScores
        return OverlayTemplate(name: "", elements: [drill, shooter, clock, summary, list] + (showsScores ? [hitFactor, points, hits] : []))
    }
}

extension OverlayRun {
    public var isEmpty: Bool { shots.isEmpty }

    /// In the recording, just after the last shot.
    public var end: Double { (shots.last?.seconds ?? 0) + 0.001 }
}
