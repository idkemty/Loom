import Foundation

/// What a layer that must stay out of screenshots does about its mask.
enum LoomCaptureMaskStep: Equatable {
    case place
    case wait
    case reuse
    case request
    case none

    /// Making a mask is costly, so availability is asked last.
    static func next(hasMask: Bool, isPending: Bool, hasSpare: Bool, isAvailable: @autoclosure () -> Bool) -> LoomCaptureMaskStep {
        if hasMask { return .place }
        if isPending { return .wait }
        if hasSpare { return .reuse }
        return isAvailable() ? .request : .none
    }
}

struct LoomCaptureMaskPlacement: Equatable {
    static let spareLimit = 32

    let frame: CGRect
    /// The bounds of the layer in the coordinates of the mask.
    let content: CGRect

    /// While the layer changes size the mask covers both sizes.
    init(bounds: CGRect, shown: CGRect?) {
        frame = shown.map(bounds.union) ?? bounds
        content = CGRect(origin: CGPoint(x: bounds.minX - frame.minX, y: bounds.minY - frame.minY), size: bounds.size)
    }

    /// The frame of another mask: over the layer, or within its capture mask.
    static func nested(in bounds: CGRect, host: CGRect?) -> CGRect {
        guard let host else { return bounds }
        return bounds.offsetBy(dx: -host.minX, dy: -host.minY)
    }
}
