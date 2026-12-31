import SwiftUI

/// App 内悬浮球（iOS 不允许覆盖其他 App，这是应用内快捷入口）
struct FloatingBall: View {
    var action: () -> Void
    @State private var offset: CGSize = .zero
    @GestureState private var dragging = false

    var body: some View {
        Circle()
            .fill(
                LinearGradient(
                    colors: [Color(red: 0.12, green: 0.44, blue: 0.92), Color(red: 0.22, green: 0.77, blue: 0.73)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: 56, height: 56)
            .overlay(
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            )
            .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
            .offset(offset)
            .gesture(
                DragGesture()
                    .updating($dragging) { _, state, _ in state = true }
                    .onChanged { value in offset = value.translation }
                    .onEnded { _ in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                            offset = .zero
                        }
                    }
            )
            .onTapGesture { action() }
            .opacity(dragging ? 0.85 : 1)
    }
}
