import Combine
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
        // Kept current (mode included), so a tray closing from its expanded state slides away
        // expanded instead of switching to its collapsed layout and heights on the way out.
        .onChange(of: model.tray?.id) { _, _ in if let tray = model.tray { held = tray } }
        .onChange(of: model.tray?.lifecycle) { _, _ in if let tray = model.tray { held = tray } }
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
    /// The fitted height of the collapsed tray or the strip, measured. Held still while the
    /// keyboard is up: a custom height and the keyboard would otherwise re-lay each other out
    /// without end.
    @State private var contentHeight: CGFloat?
    @State private var detent: PresentationDetent
    /// The content's height as last measured, kept while typing too; `contentHeight` takes it
    /// when typing ends.
    @State private var measuredHeight: CGFloat?
    /// The current touch on the compact tray was already reported (it moved).
    @State private var touchReported = false
    /// Values the quick field has saved, and how many had been saved when the last touch ended:
    /// a touch during which one was saved was a tap on a control, not a mere touch.
    @State private var valuesSaved = 0
    @State private var valuesSavedBeforeTouch = 0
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
        // Start where this tray will rest: a replacing tray at the height the last one had (its
        // own is measured at once), so the sheet does not pass through another height first.
        let carried: CGFloat? = model.trayHeight > 0 ? model.trayHeight : nil
        _contentHeight = State(initialValue: carried)
        _detent = State(initialValue: tray.lifecycle.mode == .expanded ? .large : carried.map { .height($0) } ?? .medium)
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
        // Typing follows editing, not keyboard notifications: the keyboard hides and shows again
        // while the sheet changes its detents, and following that bounce flips the detents back
        // and forth without end.
        .onReceive(Self.editingBegan) { _ in typing(true) }
        .onReceive(Self.editingEnded) { _ in typing(false) }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { endEditing() }
                    .accessibilityIdentifier("keyboard-done")
            }
        }
        .couldNotSaveAlert(isPresented: $saveFailed)
        .saveFailedAlert(model)
        .presentationDetents(detents, selection: $detent)
        .presentationBackgroundInteraction(backgroundInteraction)
        .presentationDragIndicator(mode == .strip ? .hidden : .visible)
        .onAppear { detent = restingDetent }
        .onChange(of: restingDetent) { _, resting in
            // The fitted height was measured again, the keyboard came or went, or the tray expanded.
            if detent != .large || mode == .expanded { detent = resting }
        }
        .onChange(of: contentHeight) { _, height in if let height { model.trayHeight = height } }
        .onChange(of: detent) { _, new in
            // Dragged up to full height: the same as "All n details".
            if new == .large, mode != .expanded { endEditing(); model.expandTray() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tray")
    }

    private static let editingBegan = NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)
        .merge(with: NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification))
    private static let editingEnded = NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)
        .merge(with: NotificationCenter.default.publisher(for: UITextView.textDidEndEditingNotification))

    private func typing(_ typing: Bool) {
        guard keyboardUp != typing else { return }
        keyboardUp = typing
        model.trayTyping(typing)
        // The content may have changed while its height was held: take it now.
        if !typing { adopt(measuredHeight) }
    }

    /// Whole points, ignoring sub-2 pt changes, so the detent cannot chase its own re-layout.
    private func adopt(_ measured: CGFloat?) {
        guard let measured, measured > 0 else { return }
        if contentHeight.map({ abs(measured - $0) >= 2 }) ?? true { contentHeight = measured }
    }

    /// A touch on the compact tray ended. Decided after the touch's own events have run: if it
    /// saved a value it was a tap on a control (the value's wait applies); otherwise, unless
    /// already reported as a drag, it is a touch and stops the timer.
    private func touchEnded() {
        let reported = touchReported
        touchReported = false
        Task { @MainActor in
            await Task.yield()
            let savedDuringTouch = valuesSaved != valuesSavedBeforeTouch
            valuesSavedBeforeTouch = valuesSaved
            if !savedDuringTouch, !reported { model.trayTouched() }
        }
    }

    // MARK: - Heights

    /// The fitted height: the measured content (its top padding leaves the grabber's room).
    private var fitted: PresentationDetent {
        contentHeight.map { .height($0) } ?? .medium
    }

    /// Where the tray sits when not dragged. With the keyboard up the collapsed tray keeps its
    /// fitted height (frozen, see `contentHeight`) and the system lifts it above the keyboard.
    private var restingDetent: PresentationDetent {
        mode == .expanded ? .large : fitted
    }

    private var detents: Set<PresentationDetent> {
        switch mode {
        case .expanded: [.large]
        case .strip: [fitted]
        // With the keyboard up the system would grow a sheet that offers `.large` to full height
        // (dimming the grid); offering only the fitted height keeps it a tray above the keyboard.
        case .collapsed: keyboardUp ? [fitted] : [restingDetent, .large]
        }
    }

    private var backgroundInteraction: PresentationBackgroundInteraction {
        // Undimmed at every height short of expanded (dragging to full height expands it). While
        // the keyboard lifts the tray the system still dims the grid (seen on iOS 27.2).
        mode == .expanded ? .disabled : .enabled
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
                            onSaved: { valuesSaved += 1; model.trayValueCommitted() },
                            onFailed: { saveFailed = true }))
                            // A duration's "Set" opens the whole tray with its wheels showing.
                            .environment(\.fieldInteraction, FieldInteractionAction { revealedDuration = field.id; model.expandTray() })
                            .environment(\.fixedHeightTextBox, true)
                    }
                    if tray.plan.showsAllLink { allLink }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, mode == .strip ? 8 : 20)
            .padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured in
                measuredHeight = measured.rounded(.up)
                // Held while the keyboard is up; taken when typing ends.
                if !keyboardUp { adopt(measuredHeight) }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        // The sheet itself rises above the keyboard; its content keeps its layout.
        .ignoresSafeArea(.keyboard)
        // Any touch (a drag, a press, a tap that writes nothing) stops the auto-dismiss timer;
        // a value written after it starts the shorter wait (see `TrayLifecycle`).
        // A touch that moves is a drag or a scroll, reported at once; any other touch is decided
        // when it ends.
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { drag in
                guard !touchReported, hypot(drag.translation.width, drag.translation.height) > 8 else { return }
                touchReported = true
                model.trayTouched()
            }
            .onEnded { _ in touchEnded() })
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
                        onInteraction: { model.trayTouched() },
                        onDateMoved: { model.trayDateMoved() })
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

