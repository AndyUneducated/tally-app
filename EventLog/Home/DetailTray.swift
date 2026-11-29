import EventLogCore
import SwiftData
import SwiftUI
import UIKit

/// The bottom tray after a log: "✓ Logged X · Undo", then (collapsed) the project's first optional
/// field and "All n details", or (expanded) every field and the date. A project without fields
/// gets only the title row. A system sheet: the tiles behind the collapsed tray and the strip stay
/// tappable, and every value is saved as it is chosen. See `TrayPlan` and `TrayLifecycle`.
struct DetailTray: View {
    let model: HomeModel
    /// The tray last shown, kept while the sheet slides away after the model has closed it.
    @State private var held: LoggedTray?

    init(model: HomeModel) {
        self.model = model
        _held = State(initialValue: model.tray)
    }

    var body: some View {
        Group {
            if let tray = model.tray ?? held {
                // A new log replaces the tray's content in place, with fresh state.
                TrayContent(model: model, tray: tray).id(tray.id)
            }
        }
        .onChange(of: model.tray?.id) { _, _ in if let tray = model.tray { held = tray } }
    }
}

private struct TrayContent: View {
    let model: HomeModel
    let tray: LoggedTray

    /// Read while the entry is alive; the title still shows while the tray slides away after Undo.
    @State private var projectName: String
    @State private var tint: Color
    @State private var quickField: FieldDefinition?
    @State private var quickInputs: [UUID: FieldInput]
    @State private var saveFailed = false
    @State private var keyboardUp = false
    /// The fitted height of the collapsed tray or the strip, measured.
    @State private var contentHeight: CGFloat?
    @State private var detent: PresentationDetent = .large
    /// A duration whose "Set" expanded the tray: its wheels show in the expanded list.
    @State private var revealedDuration: UUID?

    init(model: HomeModel, tray: LoggedTray) {
        self.model = model
        self.tray = tray
        let entry = tray.entry
        let alive = EntryFieldWriter.isAlive(entry)
        let project = alive ? entry.project : nil
        _projectName = State(initialValue: project?.name ?? "")
        _tint = State(initialValue: Theme.projectColor(project?.colorIndex ?? 0))
        let fields = (project?.fields ?? [])
        _quickField = State(initialValue: tray.plan.quickFieldID.flatMap { id in fields.first { $0.id == id } })
        _quickInputs = State(initialValue: alive ? EntryFieldWriter.storedInputs(of: entry) : [:])
    }

    private var mode: TrayMode {
        model.tray?.id == tray.id ? (model.tray?.lifecycle.mode ?? tray.lifecycle.mode) : tray.lifecycle.mode
    }

    var body: some View {
        Group {
            if mode == .expanded {
                expanded
            } else {
                compact
            }
        }
        .environment(\.projectTint, tint)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
            model.trayTyping(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardUp = false
            model.trayTyping(false)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { endEditing() }
                    .accessibilityIdentifier("keyboard-done")
            }
        }
        .alert("Couldn't save", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The change wasn't saved. Try again. If it keeps happening, restart the app.")
        }
        .saveFailedAlert(model)
        .presentationDetents(detents, selection: $detent)
        .presentationBackgroundInteraction(backgroundInteraction)
        .presentationDragIndicator(mode == .strip ? .hidden : .visible)
        .onAppear { detent = restingDetent }
        .onChange(of: restingDetent) { _, resting in
            // The fitted height was measured again, the keyboard came or went, or the tray expanded.
            if detent != .large || mode == .expanded { detent = resting }
        }
        .onChange(of: detent) { _, new in
            // Dragged up to full height: the same as "All n details".
            if new == .large, mode != .expanded { endEditing(); model.expandTray() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tray")
    }

    // MARK: - Heights

    /// The fitted height: the measured content (its top padding leaves the grabber's room).
    private var fitted: PresentationDetent {
        contentHeight.map { .height($0) } ?? .medium
    }

    /// Where the tray sits when not dragged. While the keyboard is up, the system's medium height:
    /// a custom height and the keyboard re-lay each other out without end.
    private var restingDetent: PresentationDetent {
        switch mode {
        case .expanded: .large
        case .strip: fitted
        case .collapsed: keyboardUp ? .medium : fitted
        }
    }

    private var detents: Set<PresentationDetent> {
        switch mode {
        case .expanded: [.large]
        case .strip: [fitted]
        case .collapsed: [restingDetent, .large]
        }
    }

    private var backgroundInteraction: PresentationBackgroundInteraction {
        mode == .expanded ? .disabled : .enabled(upThrough: restingDetent)
    }

    // MARK: - Content

    private var titleRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text("Logged \(projectName)")
                .scaledFont(15, weight: .semibold, relativeTo: .subheadline)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Undo") { endEditing(); withAnimation { model.undo() } }
                .scaledFont(15, relativeTo: .subheadline)
                .buttonStyle(.textTarget)
                .accessibilityIdentifier("tray-undo")
            if mode == .expanded {
                // The expanded tray's one primary action.
                Button("Done") { endEditing(); model.dismissTray() }
                    .scaledFont(15, relativeTo: .subheadline)
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("tray-done")
            }
        }
        .frame(minHeight: 44)
    }

    /// The strip or the collapsed tray: as tall as its content.
    private var compact: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                titleRow
                if mode == .collapsed {
                    if let field = quickField {
                        FieldSection(field: field, value: EntryFieldWriter.binding(
                            for: field, in: tray.entry, inputs: $quickInputs,
                            onSaved: { model.trayValueCommitted() }, onFailed: { saveFailed = true }))
                            // A duration's "Set" opens the whole tray with its wheels showing.
                            .environment(\.fieldInteraction, FieldInteractionAction { revealedDuration = field.id; model.expandTray() })
                    }
                    if tray.plan.showsAllLink { allLink }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, mode == .strip ? 8 : 20)
            .padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured in
                // Whole points, ignoring sub-2 pt changes, so the detent cannot chase its own re-layout.
                let height = measured.rounded(.up)
                if contentHeight.map({ abs(height - $0) >= 2 }) ?? (height > 0) { contentHeight = height }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
    }

    private var allLink: some View {
        Button { endEditing(); model.expandTray() } label: {
            HStack {
                Text("All \(tray.plan.totalFields) details")
                Spacer()
                Image(systemName: "chevron.up")
                    .accessibilityHidden(true)
            }
            .scaledFont(15, relativeTo: .subheadline)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tray-all")
    }

    /// Every field and the date, scrolling under the title row.
    private var expanded: some View {
        VStack(spacing: 0) {
            titleRow
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 8)
            ScrollViewReader { proxy in
                ScrollView {
                    EntryFieldList(
                        entry: tray.entry, tint: tint,
                        onValueCommitted: { model.trayValueCommitted() },
                        onInteraction: { model.trayTouched() })
                        .environment(\.durationToReveal, revealedDuration)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear {
                    guard let id = revealedDuration else { return }
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    private func endEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
