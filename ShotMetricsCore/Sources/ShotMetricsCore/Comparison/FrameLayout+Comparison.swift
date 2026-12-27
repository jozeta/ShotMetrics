extension FrameLayout {
    /// The longest side that every phone can encode.
    private static let longest = 3_840.0

    /// Two recordings in one frame. They always fill their places, and are never enlarged to do it, except for a small picture on top.
    ///
    /// - Parameters:
    ///   - first: the size of the first recording as shown, after any rotation.
    ///   - shortSide: instead of the one in the settings.
    public init(comparing first: Size, _ second: Size, document: ComparisonDocument, settings: ExportSettings, shortSide: Int? = nil) {
        let sizes = (document.isSwapped ? [second, first] : [first, second]).map(\.usable)
        let ratios = sizes.map { $0.width / $0.height }
        let shape = Shape(document.arrangement, ratios: ratios, frame: settings.aspect.overlayAspect?.ratio)

        // The widest frame where no recording is enlarged.
        let natural = zip(sizes, shape.areas).map { size, area in
            min(size.width / area.width, size.height * shape.ratio / area.height)
        }.min() ?? 2
        let shortest = min(natural, natural / shape.ratio), asked = Double(shortSide ?? settings.resolution.shortSide)
        let scale = min(1, asked / shortest, Self.longest / max(natural, natural / shape.ratio))
        // Encoders need even sizes.
        let width = max(2, Int((natural * scale / 2).rounded()) * 2)
        let height = max(2, Int((natural / shape.ratio * scale / 2).rounded()) * 2)

        let frame = Size(width: Double(width), height: Double(height))
        let sources = document.isSwapped ? [1, 0] : [0, 1]
        let position = settings.position.isFinite ? min(max(settings.position, 0), 1) : 0.5
        let panes = switch document.arrangement {
        case .sideBySide, .stacked:
            (0...1).map { index in
                let area = shape.area(index, in: frame)
                return Pane(source: sources[index], area: area, picture: area.filled(with: sizes[index], position: position))
            }
        case .pictureInPicture:
            [Self.whole(sources[0], sizes[0], in: frame, position),
             Self.inset(sources[1], sizes[1], in: frame, document.insetCorner)]
        case .ghost:
            [Self.whole(sources[0], sizes[0], in: frame, position), Self.ghost(sources[1], sizes[1], in: frame, document.ghost.usable)]
        }
        self.init(width: width, height: height, panes: panes, isLimited: scale * shortest < asked - 1)
    }

    private static func whole(_ source: Int, _ size: Size, in frame: Size, _ position: Double) -> Pane {
        let area = Frame(x: 0, y: 0, width: frame.width, height: frame.height)
        return Pane(source: source, area: area, picture: area.filled(with: size, position: position))
    }

    private static func inset(_ source: Int, _ size: Size, in frame: Size, _ corner: InsetCorner) -> Pane {
        let shortSide = min(frame.width, frame.height), margin = shortSide * 0.04
        // About as large whatever its shape is.
        let shape = (size.width / size.height).squareRoot()
        let room = min(1, frame.width * 0.6 / (shortSide * 0.42 * shape), frame.height * 0.6 / (shortSide * 0.42 / shape))
        let width = shortSide * 0.42 * shape * room, height = shortSide * 0.42 / shape * room
        let area = Frame(
            x: corner.isLeading ? margin : frame.width - margin - width, y: corner.isTop ? margin : frame.height - margin - height,
            width: width, height: height
        )
        return Pane(source: source, area: area, picture: area, hasOutline: true)
    }

    private static func ghost(_ source: Int, _ size: Size, in frame: Size, _ ghost: GhostSettings) -> Pane {
        let area = Frame(x: 0, y: 0, width: frame.width, height: frame.height)
        let filled = area.filled(with: size, position: 0.5)
        let width = filled.width * ghost.scale, height = filled.height * ghost.scale
        let picture = Frame(
            x: frame.width * (0.5 + ghost.x) - width / 2, y: frame.height * (0.5 + ghost.y) - height / 2, width: width, height: height
        )
        return Pane(source: source, area: area, picture: picture, opacity: ghost.opacity, rotation: ghost.rotation)
    }

    /// Where the recordings go, as parts of the frame, before its size is known.
    private struct Shape {
        /// Width divided by height.
        let ratio: Double
        /// Only those that decide the size.
        let areas: [Frame]
        private let isStacked: Bool

        init(_ arrangement: ComparisonArrangement, ratios: [Double], frame: Double?) {
            isStacked = arrangement == .stacked
            switch arrangement {
            case .sideBySide:
                // Equal halves of a chosen shape, and otherwise as wide as each recording needs.
                let part = frame == nil ? ratios[0] / (ratios[0] + ratios[1]) : 0.5
                ratio = frame ?? ratios[0] + ratios[1]
                areas = [Frame(x: 0, y: 0, width: part, height: 1), Frame(x: part, y: 0, width: 1 - part, height: 1)]
            case .stacked:
                let part = frame == nil ? ratios[1] / (ratios[0] + ratios[1]) : 0.5
                ratio = frame ?? ratios[0] * ratios[1] / (ratios[0] + ratios[1])
                areas = [Frame(x: 0, y: 0, width: 1, height: part), Frame(x: 0, y: part, width: 1, height: 1 - part)]
            case .pictureInPicture, .ghost:
                ratio = frame ?? ratios[0]
                areas = [Frame(x: 0, y: 0, width: 1, height: 1)]
            }
        }

        /// In pixels, with a thin line of background between the two.
        func area(_ index: Int, in frame: Size) -> Frame {
            let part = areas[index], half = min(frame.width, frame.height) * 0.002
            let start = index == 0 ? 0 : half
            return Frame(
                x: part.x * frame.width + (isStacked ? 0 : start), y: part.y * frame.height + (isStacked ? start : 0),
                width: part.width * frame.width - (isStacked ? 0 : half), height: part.height * frame.height - (isStacked ? half : 0)
            )
        }
    }
}

extension FrameLayout.Size {
    /// A damaged file can say anything.
    fileprivate var usable: FrameLayout.Size {
        guard width.isFinite, height.isFinite, width >= 2, height >= 2 else { return FrameLayout.Size(width: 2, height: 2) }
        return self
    }
}

extension FrameLayout.Frame {
    /// The smallest place for a whole picture that covers this one.
    fileprivate func filled(with size: FrameLayout.Size, position: Double) -> FrameLayout.Frame {
        let scale = max(width / size.width, height / size.height)
        let across = size.width * scale, down = size.height * scale
        return FrameLayout.Frame(x: x + (width - across) * position, y: y + (height - down) * position, width: across, height: down)
    }
}
