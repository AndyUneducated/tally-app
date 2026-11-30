import Foundation

/// One question Siri asks for one required field.
public struct AskStep: Equatable, Sendable, Identifiable {
    public enum Kind: Equatable, Sendable {
        case number(unit: String?)
        case count
        case rating(max: Int)
        case boolean
        /// A single choice or a scale: the live options, in order.
        case choice([FieldOption])
        case text
    }

    public var fieldID: UUID
    public var fieldName: String
    public var kind: Kind
    public var id: UUID { fieldID }
}

/// What the person said for one step. A choice is the option's label as spoken or picked.
public enum SiriAnswer: Equatable, Sendable {
    case number(Double)
    case bool(Bool)
    case text(String)
    case choice(String)
}

public enum SiriDialogueError: Error, Equatable {
    /// The answer cannot be a value of the field (out of range, not whole, blank, no such option).
    case invalid(fieldName: String)
}

/// What Siri does for a project it was asked to log.
public enum SiriPlan: Equatable, Sendable {
    /// No required field: log at once.
    case logDirectly
    /// Ask these, in field order, then save once.
    case ask([AskStep])
    /// A required field Siri cannot ask well (multi-tag, duration, a choice without options):
    /// nothing is asked or written; the person is told to open the app.
    case refuse(fieldName: String)
}

/// Siri's questions for a project's required fields. Answers are checked with the app's own rules
/// (`StatsField.accepts`); nothing is written until `commit`, which saves one entry.
@MainActor
public struct SiriDialogue {
    public private(set) var steps: [AskStep]
    public private(set) var values: [UUID: FieldInput] = [:]

    public init(steps: [AskStep]) {
        self.steps = steps
    }

    /// Which required fields to ask, or why not.
    public static func plan(for project: Project, service: EntryService) -> SiriPlan {
        var steps: [AskStep] = []
        for field in service.requiredFields(of: project) {
            guard let kind = Self.kind(of: field) else { return .refuse(fieldName: field.name) }
            steps.append(AskStep(fieldID: field.id, fieldName: field.name, kind: kind))
        }
        return steps.isEmpty ? .logDirectly : .ask(steps)
    }

    public var nextStep: AskStep? { steps.first { values[$0.fieldID] == nil } }
    public var isComplete: Bool { nextStep == nil }

    /// Records the answer to `nextStep`, or throws and records nothing.
    public mutating func answer(_ answer: SiriAnswer, field: FieldDefinition) throws {
        guard let step = nextStep, step.fieldID == field.id else { return }
        values[step.fieldID] = try Self.input(for: answer, step: step, field: field)
    }

    /// Saves one entry with all collected values. Throws `missingRequired` while unanswered.
    public func commit(_ project: Project, service: EntryService) throws -> Entry {
        try service.log(project, on: nil, values: values)
    }

    /// Runs the whole dialogue: asks each step (a second and third time after an invalid answer),
    /// then saves once. `ask` gets the step and whether the previous answer was refused.
    public static func run(
        project: Project, service: EntryService, attempts: Int = 3,
        ask: (AskStep, Bool) async throws -> SiriAnswer
    ) async throws -> Entry? {
        guard case .ask(let steps) = plan(for: project, service: service) else { return nil }
        let fields = Dictionary(uniqueKeysWithValues: (project.fields ?? []).map { ($0.id, $0) })
        var dialogue = SiriDialogue(steps: steps)
        while let step = dialogue.nextStep, let field = fields[step.fieldID] {
            var lastError: SiriDialogueError?
            for attempt in 0..<max(1, attempts) {
                let said = try await ask(step, attempt > 0)
                do {
                    try dialogue.answer(said, field: field)
                    lastError = nil
                    break
                } catch let error as SiriDialogueError {
                    lastError = error
                }
            }
            if let lastError { throw lastError }
        }
        return try dialogue.commit(project, service: service)
    }

    // MARK: - Private

    private static func kind(of field: FieldDefinition) -> AskStep.Kind? {
        switch field.type {
        case .number: .number(unit: field.unit.flatMap { $0.isEmpty ? nil : $0 })
        case .count: .count
        case .rating: .rating(max: max(1, field.ratingMax))
        case .boolean: .boolean
        case .text: .text
        case .scale, .singleChoice:
            field.options.contains { !$0.isRemoved } ? .choice(field.options.filter { !$0.isRemoved }) : nil
        case .multiTag, .duration: nil
        }
    }

    private static func input(for answer: SiriAnswer, step: AskStep, field: FieldDefinition) throws -> FieldInput {
        let invalid = SiriDialogueError.invalid(fieldName: step.fieldName)
        switch (step.kind, answer) {
        case (.number, .number(let n)), (.count, .number(let n)), (.rating, .number(let n)):
            guard StatsField(field).accepts(n) else { throw invalid }
            return .number(n)
        case (.boolean, .bool(let b)):
            return .bool(b)
        case (.text, .text(let s)):
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw invalid }
            return .text(trimmed)
        case (.choice(let options), .choice(let label)):
            let wanted = label.trimmingCharacters(in: .whitespacesAndNewlines)
            let matches = options.filter {
                $0.label.compare(wanted, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
            }
            guard matches.count == 1, let option = matches.first else { throw invalid }
            return .options([option.id])
        default:
            throw invalid
        }
    }
}
