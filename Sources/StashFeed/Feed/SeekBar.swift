import SwiftUI

/// Thin Reels-style progress bar you can tap or drag anywhere along to seek - the touch target
/// (24pt tall) is taller than the visible line so it stays easy to grab. The line itself
/// thickens while dragging (3pt -> 6pt), and a thumb + timestamp are lifted well above the
/// touch point (like a native iOS slider) so the finger itself never hides them.
struct SeekBar: View {
    let progressFraction: Double
    let durationSeconds: Double?
    let sprites: SpriteSheet?
    let onSeek: (Double) -> Void

    @State private var isDragging = false
    @State private var dragFraction: Double = 0

    private let thumbDiameter: CGFloat = 18
    private let thumbLift: CGFloat = 44

    private let previewWidth: CGFloat = 176
    private let previewHeight: CGFloat = 99

    /// Follows the finger without leaving the screen.
    private func previewCenter(barWidth: CGFloat) -> CGFloat {
        let margin: CGFloat = previewWidth / 2 + 8
        let finger: CGFloat = barWidth * CGFloat(displayFraction)
        return min(max(finger, margin), barWidth - margin)
    }

    private var previewImage: UIImage? {
        guard let durationSeconds else { return nil }
        return sprites?.image(at: durationSeconds * dragFraction)
    }

    /// While dragging, track the touch position directly rather than waiting for
    /// `progressFraction` to come back through the parent's seek round-trip.
    private var displayFraction: Double {
        isDragging ? dragFraction : progressFraction
    }

    private var barHeight: CGFloat {
        isDragging ? 6 : 3
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.white.opacity(0.3))
                    .frame(height: barHeight)
                Rectangle()
                    .fill(Color.white)
                    .frame(width: geometry.size.width * displayFraction, height: barHeight)

                if isDragging {
                    thumb(fraction: displayFraction)
                        .position(x: geometry.size.width * displayFraction, y: -thumbLift)
                    if let preview = previewImage {
                        Image(uiImage: preview)
                            .resizable()
                            .scaledToFit()
                            .frame(width: previewWidth, height: previewHeight)
                            .cornerRadius(6)
                            .position(
                                x: previewCenter(barWidth: geometry.size.width),
                                y: -thumbLift - 34 - previewHeight / 2
                            )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .animation(.easeOut(duration: 0.15), value: isDragging)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        dragFraction = min(max(value.location.x / geometry.size.width, 0), 1)
                        // With previews the video only moves on release; without, it is the preview.
                        if sprites == nil { onSeek(dragFraction) }
                    }
                    .onEnded { _ in
                        if sprites != nil { onSeek(dragFraction) }
                        isDragging = false
                    }
            )
        }
        .frame(height: 24)
    }

    private func thumb(fraction: Double) -> some View {
        VStack(spacing: 4) {
            Text(label(fraction: fraction))
                .font(.caption2)
                .foregroundColor(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.black.opacity(0.7))
                .cornerRadius(4)
                .fixedSize()
            Circle()
                .fill(Color.white)
                .frame(width: thumbDiameter, height: thumbDiameter)
                .shadow(radius: 2)
        }
    }

    private func label(fraction: Double) -> String {
        guard let durationSeconds, durationSeconds.isFinite, durationSeconds > 0 else { return "--:--" }
        return timeLabel(seconds: durationSeconds * fraction)
    }
}
