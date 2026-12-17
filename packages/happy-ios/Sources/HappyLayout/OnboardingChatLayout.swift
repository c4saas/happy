import Foundation

/// The onboarding chat uses ChatScreenLayout for the transcript and composer. These
/// controls scroll in its newest row, in the same column as a message, 8 pt apart.
public struct OnboardingChatLayout: Equatable, Sendable {
    public let frames: [CGRect]
    public let height: CGFloat

    public init(width: CGFloat, maxContentWidth: CGFloat, sizes: [CGSize]) {
        let available = Self.measure(width: width, maxContentWidth: maxContentWidth)
        var y: CGFloat = 0
        frames = sizes.map { size in
            let w = min(max(size.width, 280), available)
            let frame = CGRect(x: (width - w) / 2, y: y + 8, width: w, height: ceil(size.height))
            y = frame.maxY
            return frame
        }
        height = y
    }

    public static func measure(width: CGFloat, maxContentWidth: CGFloat) -> CGFloat {
        max(0, min(width, maxContentWidth) - 32)
    }
}
