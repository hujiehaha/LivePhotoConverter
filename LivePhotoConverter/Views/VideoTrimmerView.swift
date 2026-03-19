import SwiftUI

struct VideoTrimmerView: View {
    let thumbnails: [UIImage]
    let duration: Double
    @Binding var startTime: Double
    @Binding var endTime: Double

    private let minDuration: Double = 1.0
    private let maxDuration: Double = 3.0
    private let handleWidth: CGFloat = 16
    private let trimmerHeight: CGFloat = 70

    @State private var dragStartStart: Double = 0
    @State private var dragStartEnd: Double = 0

    var body: some View {
        GeometryReader { geometry in
            let usableWidth = geometry.size.width - handleWidth * 2

            ZStack(alignment: .leading) {
                // Thumbnail strip
                thumbnailStrip(width: geometry.size.width)

                // Dimmed left region
                Rectangle()
                    .fill(Color.black.opacity(0.55))
                    .frame(width: leftX(usableWidth: usableWidth))

                // Dimmed right region
                Rectangle()
                    .fill(Color.black.opacity(0.55))
                    .frame(width: max(0, geometry.size.width - rightX(usableWidth: usableWidth) - handleWidth))
                    .offset(x: rightX(usableWidth: usableWidth) + handleWidth)

                // Selection border
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.yellow, lineWidth: 3)
                    .frame(
                        width: rightX(usableWidth: usableWidth) - leftX(usableWidth: usableWidth) + handleWidth * 2,
                        height: trimmerHeight
                    )
                    .offset(x: leftX(usableWidth: usableWidth) - handleWidth)

                // Left handle
                trimHandle(isLeft: true)
                    .offset(x: leftX(usableWidth: usableWidth) - handleWidth)
                    .gesture(leftDragGesture(usableWidth: usableWidth))

                // Right handle
                trimHandle(isLeft: false)
                    .offset(x: rightX(usableWidth: usableWidth))
                    .gesture(rightDragGesture(usableWidth: usableWidth))

                // Center drag area
                Rectangle()
                    .fill(Color.white.opacity(0.001))
                    .frame(
                        width: max(1, rightX(usableWidth: usableWidth) - leftX(usableWidth: usableWidth)),
                        height: trimmerHeight
                    )
                    .offset(x: leftX(usableWidth: usableWidth))
                    .gesture(centerDragGesture(usableWidth: usableWidth))
            }
        }
        .frame(height: trimmerHeight)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Subviews

    private func thumbnailStrip(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            if thumbnails.isEmpty {
                Rectangle()
                    .fill(Color.gray.opacity(0.3))
            } else {
                ForEach(thumbnails.indices, id: \.self) { index in
                    Image(uiImage: thumbnails[index])
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: width / CGFloat(thumbnails.count), height: trimmerHeight)
                        .clipped()
                }
            }
        }
    }

    private func trimHandle(isLeft: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Color.yellow)
            .frame(width: handleWidth, height: trimmerHeight)
            .overlay {
                Image(systemName: "chevron.compact.\(isLeft ? "left" : "right")")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.black)
            }
    }

    // MARK: - Position Helpers

    private func leftX(usableWidth: CGFloat) -> CGFloat {
        guard duration > 0 else { return handleWidth }
        return handleWidth + usableWidth * (startTime / duration)
    }

    private func rightX(usableWidth: CGFloat) -> CGFloat {
        guard duration > 0 else { return handleWidth }
        return handleWidth + usableWidth * (endTime / duration)
    }

    // MARK: - Gestures

    @State private var isDragging = false

    private func captureStart() {
        if !isDragging {
            isDragging = true
            dragStartStart = startTime
            dragStartEnd = endTime
        }
    }

    private func leftDragGesture(usableWidth: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                captureStart()
                let timeDelta = (value.translation.width / usableWidth) * duration
                var newStart = dragStartStart + timeDelta
                newStart = max(0, min(newStart, endTime - minDuration))
                if endTime - newStart <= maxDuration {
                    startTime = newStart
                }
            }
            .onEnded { _ in
                isDragging = false
            }
    }

    private func rightDragGesture(usableWidth: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                captureStart()
                let timeDelta = (value.translation.width / usableWidth) * duration
                var newEnd = dragStartEnd + timeDelta
                newEnd = min(duration, max(newEnd, startTime + minDuration))
                if newEnd - startTime <= maxDuration {
                    endTime = newEnd
                }
            }
            .onEnded { _ in
                isDragging = false
            }
    }

    private func centerDragGesture(usableWidth: CGFloat) -> some Gesture {
        DragGesture()
            .onChanged { value in
                captureStart()
                let rangeDuration = dragStartEnd - dragStartStart
                let timeDelta = (value.translation.width / usableWidth) * duration

                var newStart = dragStartStart + timeDelta
                var newEnd = dragStartEnd + timeDelta

                if newStart < 0 {
                    newStart = 0
                    newEnd = rangeDuration
                }
                if newEnd > duration {
                    newEnd = duration
                    newStart = duration - rangeDuration
                }

                startTime = newStart
                endTime = newEnd
            }
            .onEnded { _ in
                isDragging = false
            }
    }
}

#Preview {
    VideoTrimmerView(
        thumbnails: [],
        duration: 10.0,
        startTime: .constant(2.0),
        endTime: .constant(5.0)
    )
    .padding()
}
