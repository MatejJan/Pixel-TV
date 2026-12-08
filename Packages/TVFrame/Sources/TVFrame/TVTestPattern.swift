import SwiftUI

/// Colour bars with a grid and circle, used to check placement and aspect without a
/// capture card. The circle should look round when the 4:3 aspect is correct.
public struct TVTestPattern: View {
    public init() {}

    private static let bars: [Color] = [
        .white, .yellow, .cyan, .green,
        Color(red: 1, green: 0, blue: 1), .red, .blue,
    ]

    public var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                HStack(spacing: 0) {
                    ForEach(Self.bars.indices, id: \.self) { Self.bars[$0] }
                }
                Path { path in
                    for i in 1..<16 {
                        let x = size.width * CGFloat(i) / 16
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    for i in 1..<12 {
                        let y = size.height * CGFloat(i) / 12
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                    }
                }
                .stroke(Color.black.opacity(0.35), lineWidth: 1)
                Circle()
                    .stroke(Color.black, lineWidth: max(2, size.height / 120))
                    .frame(width: size.height * 0.8, height: size.height * 0.8)
                Rectangle()
                    .stroke(Color.black, lineWidth: max(2, size.height / 120))
            }
        }
    }
}
