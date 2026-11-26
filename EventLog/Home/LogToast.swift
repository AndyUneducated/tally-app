import SwiftUI

/// "Logged X  [Undo] [Add details]", shown for a few seconds after a tap.
struct LogToast: View {
    let projectName: String
    let onUndo: () -> Void
    let onDetails: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text("Logged \(projectName)")
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Undo", action: onUndo)
                .accessibilityIdentifier("toast-undo")
            Button("Add details", action: onDetails)
                .accessibilityIdentifier("toast-details")
        }
        .font(.system(size: 13))
        .fontWeight(.regular)
        .foregroundStyle(Theme.toastForeground)
        .buttonStyle(ToastButtonStyle())
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Theme.toastBackground, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }
}

private struct ToastButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(Theme.toastAccent)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
