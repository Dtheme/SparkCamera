import Foundation

/// Store one snapshot per gesture, including the reset baseline of the chosen preset.
struct SCEditHistory {
    struct Edit: Equatable {
        var name = "原图"
        var baseline = SCFilterTemplate.templates[0].toParameters()
        var values = SCFilterTemplate.templates[0].toParameters()

        var isOriginal: Bool { values == SCFilterTemplate.templates[0].toParameters() }
        var parameters: SCFilterTemplate.FilterParameters {
            SCFilterTemplate.customTemplate(name: name, parameters: values).parameters
        }
        var modified: Set<SCFilterParameter> {
            Set(SCFilterParameter.allCases.filter { parameter in
                guard let key = parameter.key else { return false }
                return abs((values[key] ?? 0) - (baseline[key] ?? 0)) > 0.0001
            })
        }
    }

    private(set) var current = Edit()
    private var past = [Edit]()
    private var future = [Edit]()
    private var beforeDrag: Edit?
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    mutating func beginDrag() { beforeDrag = current }
    mutating func endDrag() {
        guard let beforeDrag else { return }
        self.beforeDrag = nil
        record(beforeDrag)
    }

    mutating func select(_ template: SCFilterTemplate) {
        endDrag()
        let previous = current
        let values = template.toParameters()
        current = Edit(name: template.name, baseline: values, values: values)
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
