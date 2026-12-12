import Foundation

/// Store one snapshot per gesture, including the reset baseline of the chosen preset.
struct SCEditHistory {
    struct Edit: Equatable {
        static let neutral = SCFilterTemplate.templates[0].toParameters()
        var name = "原图"
        var recipe = neutral
        var strength = 100
        var baseline = neutral
        var values = neutral
        var overrides = Set<SCFilterParameter>()
        var canBlend: Bool { recipe != Self.neutral }
        var framing = SCFraming()
        var isOriginal: Bool { values == Self.neutral && framing.aspect == nil }

        /// Different recipes that produce identical pixels count as the same save.
        struct Output: Equatable {
            let values: [String: Float]
            let framing: SCFraming
        }
        var output: Output { Output(values: values, framing: framing) }

        var title: String {
            if !canBlend {
                if values != Self.neutral { return "手动调整" }
                return isOriginal ? "原图" : "重新构图"
            }
            return strength == 100 ? name : "\(name)  \(strength)%"
        }

        /// Blend only the recipe. A deliberate manual override remains unchanged.
        mutating func blend(to percent: Int) {
            guard canBlend else { return }
            strength = min(100, max(0, percent))
            let mix = Float(strength) / 100
            for parameter in SCFilterParameter.allCases {
                guard let key = parameter.key, let full = recipe[key], let original = Self.neutral[key] else { continue }
                let adjusted = strength == 100 ? full : original + (full - original) * mix
                if !overrides.contains(parameter) { values[key] = adjusted }
                baseline[key] = adjusted
            }
        }
        var parameters: SCFilterTemplate.FilterParameters {
            SCFilterTemplate.customTemplate(name: name, parameters: values).parameters
        }
        var modified: Set<SCFilterParameter> { overrides }
    }

    init(startingWith edit: Edit = Edit()) { current = edit }

    private(set) var current: Edit
    private var past = [Edit]()
    private var future = [Edit]()
    private var beforeDrag: Edit?
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    mutating func beginDrag() {
        if beforeDrag == nil { beforeDrag = current }
    }

    mutating func setStrength(_ value: Float) {
        guard value.isFinite else { return }
        let previous = current
        current.blend(to: Int(min(100, max(0, value)).rounded()))
        if beforeDrag == nil { record(previous) }
    }

    /// Updating a saved recipe's name must also update existing undo and redo snapshots.
    mutating func rename(_ name: String, to replacement: String) {
        endDrag()
        for index in past.indices where past[index].name == name { past[index].name = replacement }
        for index in future.indices where future[index].name == name { future[index].name = replacement }
        if current.name == name { current.name = replacement }
    }
    mutating func endDrag() {
        guard let beforeDrag else { return }
        self.beforeDrag = nil
        record(beforeDrag)
    }

    mutating func select(_ template: SCFilterTemplate) {
        endDrag()
        let previous = current
        let values = template.toParameters()
        current = Edit(name: template.name, recipe: values, baseline: values, values: values, framing: previous.framing)
        record(previous)
    }

    mutating func restore() {
        endDrag()
        let previous = current
        current = Edit()
        record(previous)
    }

    mutating func reframe(_ framing: SCFraming) {
        endDrag()
        let previous = current
        current.framing = framing
        record(previous)
    }

    mutating func change(_ parameter: SCFilterParameter, uiValue: Float?) {
        guard let key = parameter.key else { return }
        let previous = current
        if let uiValue {
            guard uiValue.isFinite else { return }
            current.values[key] = parameter.uiToEngine(min(parameter.maxValue, max(parameter.minValue, uiValue)))
        } else {
            current.values[key] = current.baseline[key]
        }
        if current.values[key] == current.baseline[key] {
            current.overrides.remove(parameter)
        } else {
            current.overrides.insert(parameter)
        }
        if beforeDrag == nil { record(previous) }
    }

    private mutating func record(_ previous: Edit) {
        guard previous != current else { return }
        if past.count == 60 { past.removeFirst() }
        past.append(previous)
        future.removeAll(keepingCapacity: true)
    }

    mutating func undo() {
        endDrag()
        guard let last = past.popLast() else { return }
        future.append(current)
        current = last
    }

    mutating func redo() {
        endDrag()
        guard let next = future.popLast() else { return }
        past.append(current)
        current = next
    }
}
