import SwiftUI

/// "Logged X  [Undo] [Add details]", shown for a few seconds after a tap.
struct LogToast: View {
    let projectName: String
    let onUndo: () -> Void
    let onDetails: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes the message gets its own lines and the buttons sit below it.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        layout {
            Text("Logged \(projectName)")
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 20) {
                Button("Undo", action: onUndo)
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("toast-undo")
                Button("Add details", action: onDetails)
                    .fontWeight(.regular)
                    .accessibilityIdentifier("toast-details")
            }
        }
        .scaledFont(13)
        .foregroundStyle(Theme.toastForeground)
        .buttonStyle(ToastButtonStyle())
        .padding(.horizontal, 14)
        .padding(.vertical, typeSize.isAccessibilitySize ? 10 : 4)   // the buttons' 44 pt hit areas give the height
        .background(Theme.toastBackground, in: .rect(cornerRadius: Theme.Radius.toast))
        .accessibilityElement(children: .contain)
    }
}

private struct ToastButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.toastAccent)   // ≥ 4.5:1 on the toast in both appearances
            .minimumTapTarget()
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
