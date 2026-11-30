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
    /// True while a finger is down on the compact tray; the system resets it when the touch ends
    /// or is cancelled (say, by the scroll view), so a cancelled touch cannot leave state behind.
    @GestureState private var isPressing = false
    /// The current touch was already reported (it moved).
    @State private var touchReported = false
    /// When the quick field last saved a value. A touch that ends with a value saved around its
    /// end was a tap on a control, not a mere touch.
    @State private var lastValueSaved: ContinuousClock.Instant?
    /// Reports a stationary hold as a touch after `holdDelay` (cancelled when the touch ends), so
    /// a finger resting on the tray longer than the time left never has it close underneath.
    @State private var holdTask: Task<Void, Never>?
    /// The bottom safe area the sheet adds below its content (the home indicator's band); the
    /// fitted height leaves it out so no empty band shows under the last row.
    @State private var bottomInset: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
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

    /// A finger on the compact tray moved: more than a few points is a drag or a scroll, which
    /// never saves a value, so it is reported at once.
    private func touchChanged(_ drag: DragGesture.Value) {
        if holdTask == nil, !touchReported { startHoldTimer() }
        guard !touchReported, hypot(drag.translation.width, drag.translation.height) > 8 else { return }
        reportTouch()
    }

    private func reportTouch() {
        holdTask?.cancel()
        holdTask = nil
        touchReported = true
        model.trayTouched()
    }

    /// Started on touch-down: a touch still down (and unreported) after `holdDelay` is a touch.
    /// A control that saves a value at the end of a long press still restarts the shorter wait.
    private func startHoldTimer() {
        let trayID = tray.id
        holdTask = Task { @MainActor in
            try? await Task.sleep(for: Self.holdDelay)
            guard !Task.isCancelled, isPressing, !touchReported, model.tray?.id == trayID else { return }
            reportTouch()
        }
    }

    private static let holdDelay: Duration = .milliseconds(500)

    /// A touch on the compact tray ended without moving. A control's action fires at the same
    /// touch-up, and inside a scroll view this gesture's events can arrive before or after it,
    /// so the decision is made a moment later by time, not by order: a value saved within
    /// `tapWindow` of the touch's end means a tap on a control (the value's wait applies);
    /// otherwise it is a touch and stops the timer. Values typed earlier are well outside it.
    private func touchEnded() {
        holdTask?.cancel()
        holdTask = nil
        let reported = touchReported
        touchReported = false
        guard !reported else { return }
        let ended = ContinuousClock.now
        let trayID = tray.id
        Task { @MainActor in
            try? await Task.sleep(for: Self.tapWindow)
            if let saved = lastValueSaved, saved > ended - Self.tapWindow * 2 { return }
            guard model.tray?.id == trayID else { return }
            model.trayTouched()
        }
    }

    /// How far around a touch's end a value it saved may land (before: 2×, after: 1×).
    private static let tapWindow: Duration = .milliseconds(150)

    // MARK: - Heights

    /// The fitted height: the measured content (its top padding leaves the grabber's room).
    private var fitted: PresentationDetent {
        contentHeight.map { .height(max(44, $0 - bottomInset + (mode == .strip ? 0 : Self.bottomMargin))) } ?? .medium
    }

    /// Room kept under the last row, so it does not sit against the sheet's rounded corner.
    private static let bottomMargin: CGFloat = 8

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

    /// At accessibility text sizes the title gets the full width (a long name wraps instead of
    /// truncating) and Undo (and Done) sit on their own row below, at the trailing edge.
    @ViewBuilder
    private var titleRow: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    checkmark
                    title.lineLimit(4)
                }
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    actions
                }
            }
        } else {
            HStack(spacing: 8) {
                checkmark
                title.lineLimit(2)
                actions
            }
            .frame(minHeight: 44)
        }
    }

    private var checkmark: some View {
        Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(tint)
            .accessibilityHidden(true)
    }

    private var title: some View {
        Text("Logged \(projectName)")
            .scaledFont(15, weight: .semibold, relativeTo: .subheadline)
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var actions: some View {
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

    /// The strip or the collapsed tray: as tall as its content.
    private var compact: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                titleRow
                if mode == .collapsed {
                    if let field = quickField {
                        FieldSection(field: field, value: EntryFieldWriter.binding(
                            for: field, in: tray.entry, inputs: $quickInputs,
                            onSaved: { lastValueSaved = .now; model.trayValueCommitted() },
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
        // The sheet itself rises above the keyboard; its content keeps its layout. The bottom
        // band is not content room: the fitted height leaves it out (see `fitted`).
        .ignoresSafeArea(.keyboard)
        .ignoresSafeArea(.container, edges: .bottom)
        .background {
            Color.clear.onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset in
                if !keyboardUp { bottomInset = inset.rounded() }
            }
        }
        // Any touch (a drag, a press, a tap that writes nothing) stops the auto-dismiss timer;
        // a value written by it starts the shorter wait instead (see `TrayLifecycle`).
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .updating($isPressing) { _, pressing, _ in pressing = true }
            .onChanged(touchChanged)
            .onEnded { _ in touchEnded() })
        // Ended or cancelled: a cancelled touch (no `onEnded`) must not carry over to the next.
        .onChange(of: isPressing) { _, pressing in
            if !pressing {
                touchReported = false
                holdTask?.cancel()
                holdTask = nil
            }
        }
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
