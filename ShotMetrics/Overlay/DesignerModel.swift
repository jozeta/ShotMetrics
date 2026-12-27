import Foundation
import Observation
import ShotMetricsCore

/// What the user does to the overlay on the picture and in the panel below it.
///
/// Changes go through the editor, so that they are saved and undone like all others. Everything on the picture is in
/// the pixels of the preview frame.
@MainActor
@Observable
final class DesignerModel {
    /// One or two fingers on the picture.
    struct Touch: Equatable {
        var start: CGPoint
        var translation = CGSize.zero
        /// Only with two fingers, or on the handle.
        var magnification: Double?
        /// Degrees clockwise.
        var rotation: Double?
        /// Where the video is, because elements come and go.
        var seconds: Double

        /// The handle follows the finger when only its distance to the middle counts.
        static func resizing(from: CGPoint, end: CGPoint, around centre: CGPoint, seconds: Double) -> Touch {
            let before = hypot(from.x - centre.x, from.y - centre.y), now = hypot(end.x - centre.x, end.y - centre.y)
            return Touch(start: from, magnification: now / max(before, 1), seconds: seconds)
        }

        /// Only the direction from the middle counts.
        static func turning(from: CGPoint, end: CGPoint, around centre: CGPoint, seconds: Double) -> Touch {
            let before = atan2(from.y - centre.y, from.x - centre.x), now = atan2(end.y - centre.y, end.x - centre.x)
            return Touch(start: from, rotation: (now - before) * 180 / .pi, seconds: seconds)
        }

        var isPinch: Bool { magnification != nil || rotation != nil }
    }

    struct Guides: Equatable {
        var vertical: Double?
        var horizontal: Double?
    }

    /// How close to a line an element has to be to jump to it, as a part of the frame.
    private static let snapDistance = 0.015
    /// Small texts can be hit from a little outside. A part of the frame's shorter side.
    private static let reach = 0.035

    let editor: EditorModel
    private(set) var selection: OverlayElement.ID?
    private(set) var guides = Guides()
    var showsSafeArea = true

    private let positionAtStart: Int
    /// How far this screen has undone. Later steps in the history that can be redone were undone before it opened.
    private var undoneHere = 0
    /// The place of the touched element when the fingers came down.
    private var placementAtStart: OverlayPlacement?
    /// From the middle of the element to where its place is measured, as a part of the frame. 0 when that is the middle.
    private var edgeAtStart = 0.0
    /// As they were before the touch, in case the first finger turns out to be a part of a pinch.
    private var selectionBefore: OverlayElement.ID?
    private var elementBefore: OverlayElement?
    private var hasPinched = false
    private var isTouching = false
    private var pendingSave: Task<Void, Never>?

    init(editor: EditorModel) {
        self.editor = editor
        positionAtStart = editor.historyPosition
    }

    // MARK: What is shown

    var template: OverlayTemplate { editor.template }
    var settings: ExportSettings {
        get { editor.exportSettings }
        set { editor.setExport(newValue) }
    }
    var showsScores: Bool {
        get { template.showsScores }
        set { changeTemplate { $0.showsScores = newValue } }
    }
    private var layout: FrameLayout { editor.layout(for: settings, shortSide: EditorModel.previewShortSide) }
    var aspect: OverlayAspect { layout.overlayAspect }
    var frame: CGSize { CGSize(width: layout.width, height: layout.height) }

    var selected: OverlayElement? { template.elements.first { $0.id == selection } }

    func boxes(at seconds: Double) -> [OverlayElement.ID: OverlayBox] {
        let painting = editor.painting
        return painting.renderer.boxes(of: painting.scene(at: seconds, aspect: aspect), in: frame)
    }

    /// The box of the selected element. One that isn't visible right now gets a small one where it will appear.
    func selectedBox(at seconds: Double) -> OverlayBox? {
        guard let selected else { return nil }
        if let box = boxes(at: seconds)[selected.id] { return box }
        let place = selected.placement(for: aspect)
        let height = place.size * min(frame.width, frame.height)
        // The countdown is a single digit, and the others are mostly words. Never so large that nothing else can be reached.
        let width = min(height * (selected.kind == .countdown ? 0.7 : 3), frame.width * 0.9)
        return OverlayBox(
            centre: CGPoint(x: place.x * frame.width - selected.anchor.side * width, y: place.y * frame.height),
            size: CGSize(width: width, height: height * 1.4), rotation: place.rotation
        )
    }

    func isVisible(_ id: OverlayElement.ID, at seconds: Double) -> Bool {
        boxes(at: seconds)[id] != nil
    }

    // MARK: Selecting

    func select(_ id: OverlayElement.ID?) {
        savePending()
        selection = id
    }

    func element(at point: CGPoint, seconds: Double) -> OverlayElement.ID? {
        var boxes = boxes(at: seconds)
        if let selection { boxes[selection] = selectedBox(at: seconds) }
        let reach = Self.reach * min(frame.width, frame.height)
        // The one on top is what the user sees and means.
        return template.elements.last { boxes[$0.id]?.contains(point, reach: reach) ?? false }?.id
    }

    // MARK: Moving, resizing and turning

    func touch(_ touch: Touch) {
        if !isTouching { begin(touch) }
        if touch.isPinch, !hasPinched { beginPinch(touch) }
        guard let start = placementAtStart, let selected else { return }
        var place = selected.placement(for: aspect)
        if touch.isPinch {
            place.size = touch.magnification.map { Self.size(start.size * $0) } ?? start.size
            place.rotation = touch.rotation.map { OverlaySnapping.angle(start.rotation + $0) } ?? start.rotation
            // Grows from its middle, also when its place is measured to an edge.
            place.x = start.x + edgeAtStart * (place.size / start.size - 1)
        } else if !hasPinched {
            // After a pinch, the last finger to leave must not drag the element along.
            let others = template.elements.filter { $0.id != selected.id && !$0.isHidden }.map { middle(of: $0, seconds: touch.seconds) }
            let snapped = OverlaySnapping.snap(
                x: start.x - edgeAtStart + touch.translation.width / frame.width, y: start.y + touch.translation.height / frame.height,
                to: others, within: Self.snapDistance
            )
            place.x = snapped.x + edgeAtStart
            place.y = snapped.y
            guides = Guides(vertical: snapped.verticalGuide, horizontal: snapped.horizontalGuide)
        }
        if place != selected.placement(for: aspect) { change(isFinal: false) { $0.setPlacement(place, for: aspect) } }
    }

    private func begin(_ touch: Touch) {
        savePending()
        isTouching = true
        hasPinched = false
        placementAtStart = nil
        selectionBefore = selection
        elementBefore = nil
        guard !touch.isPinch, let target = element(at: touch.start, seconds: touch.seconds) else { return }
        selection = target
        elementBefore = selected
        guard var place = selected?.placement(for: aspect) else { return }
        // Elements are kept inside the frame, so it can be shown somewhere else than where it was put.
        rememberEdge(at: touch.seconds)
        if let shown = boxes(at: touch.seconds)[target] {
            place.x = shown.centre.x / frame.width + edgeAtStart
            place.y = shown.centre.y / frame.height
        }
        placementAtStart = place
    }

    private func rememberEdge(at seconds: Double) {
        let width = selectedBox(at: seconds)?.size.width ?? 0
        edgeAtStart = (selected?.anchor.side ?? 0) * width / frame.width
    }

    /// What the eye lines things up by, whatever their place is measured to.
    private func middle(of element: OverlayElement, seconds: Double) -> OverlaySnapping.Point {
        let place = element.placement(for: aspect)
        guard element.anchor != .center, let box = boxes(at: seconds)[element.id] else { return .init(x: place.x, y: place.y) }
        return .init(x: box.centre.x / frame.width, y: place.y)
    }

    /// The first finger is often down a moment before the second, and what it did then wasn't meant.
    private func beginPinch(_ touch: Touch) {
        hasPinched = true
        guides = Guides()
        if let elementBefore, elementBefore != selected { change(isFinal: false) { $0 = elementBefore } }
        // Two fingers rarely fit on the element itself, so they work on the selected one from anywhere.
        selection = selectionBefore ?? element(at: touch.start, seconds: touch.seconds)
        placementAtStart = selected?.placement(for: aspect)
        rememberEdge(at: touch.seconds)
    }

    /// Also called when the system interrupts the touch.
    func endTouch() {
        isTouching = false
        placementAtStart = nil
        guides = Guides()
        savePending()
    }

    private static func size(_ size: Double) -> Double {
        guard size.isFinite else { return OverlayPlacement.sizes.lowerBound }
        return min(max(size, OverlayPlacement.sizes.lowerBound), OverlayPlacement.sizes.upperBound)
    }

    // MARK: Changing

    /// - Parameter isFinal: false for something that changes many times in a row, such as a slider. It becomes one step to
    ///   undo when it has been still for a moment.
    func change(isFinal: Bool = true, _ change: (inout OverlayElement) -> Void) {
        changeTemplate(isFinal: isFinal) { template in
            guard let index = template.elements.firstIndex(where: { $0.id == selection }) else { return }
            change(&template.elements[index])
        }
    }

    func changeTemplate(isFinal: Bool = true, _ change: (inout OverlayTemplate) -> Void) {
        // Something else has started, so the last series is over.
        if isFinal { savePending() }
        var changed = template
        change(&changed)
        editor.setOverlay(changed, isFinal: isFinal)
        guard !isFinal else { return }
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.8))
            guard !Task.isCancelled, let self, !self.isTouching else { return }
            self.savePending()
        }
    }

    /// Call before leaving, too.
    func savePending() {
        guard let task = pendingSave else { return }
        task.cancel()
        pendingSave = nil
        editor.setOverlay(template)
    }

    func use(_ template: OverlayTemplate) {
        selection = nil
        changeTemplate { $0 = template }
    }

    func add(_ kind: OverlayElement.Kind, imageID: UUID? = nil) {
        var element = OverlayElement.new(kind)
        element.imageID = imageID
        changeTemplate { $0.elements.append(element) }
        selection = element.id
    }

    func duplicateSelected() {
        guard let copy = selected?.duplicated() else { return }
        changeTemplate { $0.elements.append(copy) }
        selection = copy.id
    }

    func removeSelected() {
        changeTemplate { template in template.elements.removeAll { $0.id == selection } }
        selection = nil
    }

    func toggleHidden(_ id: OverlayElement.ID) {
        changeTemplate { template in
            guard let index = template.elements.firstIndex(where: { $0.id == id }) else { return }
            template.elements[index].isHidden.toggle()
        }
    }

    func canMoveSelected(forward: Bool) -> Bool {
        selection != nil && selection != (forward ? template.elements.last?.id : template.elements.first?.id)
    }

    /// Forward is towards the viewer.
    func moveSelected(forward: Bool) {
        changeTemplate { template in
            guard let index = template.elements.firstIndex(where: { $0.id == selection }) else { return }
            let other = forward ? index + 1 : index - 1
            if template.elements.indices.contains(other) { template.elements.swapAt(index, other) }
        }
    }

    var showsCountdown: Bool {
        get { template.elements.contains { $0.kind == .countdown && !$0.isHidden } }
        set {
            changeTemplate { template in
                // Hidden rather than removed, so that its look is kept.
                for index in template.elements.indices where template.elements[index].kind == .countdown {
                    template.elements[index].isHidden = !newValue
                }
                if newValue, !template.elements.contains(where: { $0.kind == .countdown }) { template.elements.append(.new(.countdown)) }
            }
        }
    }

    /// The picture may arrive when something else has been selected.
    func setLogo(_ imageID: UUID, for id: OverlayElement.ID) {
        changeTemplate { template in
            guard let index = template.elements.firstIndex(where: { $0.id == id }) else { return }
            template.elements[index].imageID = imageID
        }
    }

    // MARK: Undo

    /// Only what was done here. Undoing a marker that isn't on screen would confuse.
    var canUndo: Bool { pendingSave != nil || (editor.canUndo && editor.historyPosition > positionAtStart) }
    var canRedo: Bool { pendingSave == nil && undoneHere > 0 && editor.canRedo }

    func undo() {
        savePending()
        guard canUndo else { return }
        editor.undo()
        undoneHere += 1
        if selected == nil { selection = nil }
    }

    func redo() {
        guard canRedo else { return }
        editor.redo()
        undoneHere -= 1
        if selected == nil { selection = nil }
    }
}

extension OverlayBox {
    func contains(_ point: CGPoint, reach: Double) -> Bool {
        let angle = -rotation * .pi / 180
        let (across, down) = (point.x - centre.x, point.y - centre.y)
        // Turned back, the box is upright.
        let turned = CGPoint(x: across * cos(angle) - down * sin(angle), y: across * sin(angle) + down * cos(angle))
        return abs(turned.x) <= size.width / 2 + reach && abs(turned.y) <= size.height / 2 + reach
    }
}
