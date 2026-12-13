import CoreGraphics
import Foundation

/// One post-activation observation allowance, including snapshot traversal.
struct RecoveryOCRSelectionWindow {
    enum Failure: Error, Equatable, CustomStringConvertible {
        case expired
        case nodeLimit
        case duplicateSwitch

        var description: String {
            switch self {
            case .expired: "OCR selection deadline expired"
            case .nodeLimit: "OCR selection snapshot exceeded 10000 nodes"
            case .duplicateSwitch: "OCR selection snapshot has duplicate target switches"
            }
        }
    }

    struct Observation {
        let matches: Int
        let value: String?
        let frame: CGRect?

        var selected: Bool { matches == 1 && value == "1" }
    }

    /// Admission for the single permitted second activation after an activation
    /// that left no trace. Every proof is required; a missing or contradictory
    /// proof refuses the retry and the caller then fails exactly as it did
    /// before this gate existed. The gate never decides success: the second
    /// activation still has to produce the exact selected value in its own
    /// bounded window.
    enum RetryAdmission: Equatable, CustomStringConvertible {
        case allowed
        case refused(String)

        var description: String {
            switch self {
            case .allowed: "allowed"
            case let .refused(reason): "refused(\(reason))"
            }
        }
    }

    static func retryAdmission(observation: Observation?, admittedFrame: CGRect,
                               regionAvailable: Bool, regionUnchanged: Bool) -> RetryAdmission {
        guard let observation, observation.matches == 1 else { return .refused("no exact target switch") }
        guard observation.value == "0" else { return .refused("value left zero") }
        guard observation.frame == admittedFrame else { return .refused("switch frame changed") }
        guard regionAvailable else { return .refused("region unavailable") }
        guard regionUnchanged else { return .refused("region changed") }
        return .allowed
    }

    private let clock: () -> TimeInterval
    private let end: TimeInterval

    init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
        end = clock() + 10
    }

    func remaining() throws -> TimeInterval {
        let value = end - clock()
        guard value > 0 else { throw Failure.expired }
        return value
    }

    /// The supplied accessors read only the immutable snapshot, never live UI.
    func observe<Node>(identifier: String, snapshot: () throws -> Node,
                       children: (Node) -> [Node], isSwitch: (Node) -> Bool,
                       identifierOf: (Node) -> String, value: (Node) -> String?,
                       frame: (Node) -> CGRect) throws -> Observation {
        _ = try remaining()
        let root = try snapshot()
        _ = try remaining()
        var pending = [root]
        var visited = 0
        var matches = 0
        var selectedValue: String?
        var selectedFrame: CGRect?
        while let node = pending.popLast() {
            _ = try remaining()
            visited += 1
            guard visited <= 10_000 else { throw Failure.nodeLimit }
            if isSwitch(node) && identifierOf(node) == identifier {
                matches += 1
                guard matches == 1 else { throw Failure.duplicateSwitch }
                selectedValue = value(node)
                selectedFrame = frame(node)
            }
            let descendants = children(node)
            guard descendants.count <= 10_000 - visited - pending.count else { throw Failure.nodeLimit }
            pending.append(contentsOf: descendants.reversed())
            _ = try remaining()
        }
        _ = try remaining()
        return Observation(matches: matches, value: selectedValue, frame: selectedFrame)
    }
}
