import Foundation

/// Undo/redo stack of whole-document snapshots.
struct History<State> {
    private(set) var past: [State] = []
    private(set) var future: [State] = []
    let limit: Int

    init(limit: Int = 60) {
        self.limit = max(1, limit)
    }

    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    /// Call with the state *before* a change.
    mutating func record(_ previous: State) {
        past.append(previous)
        if past.count > limit {
            past.removeFirst(past.count - limit)
        }
        future.removeAll()
    }

    mutating func undo(current: State) -> State? {
        guard let previous = past.popLast() else { return nil }
        future.append(current)
        return previous
    }

    mutating func redo(current: State) -> State? {
        guard let next = future.popLast() else { return nil }
        past.append(current)
        return next
    }
}
