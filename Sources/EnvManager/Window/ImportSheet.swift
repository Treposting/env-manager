import EnvCore
import SwiftUI

/// Shows what a pasted or dropped `.env` would change, and where it goes, before saving.
struct ImportSheet: View {
    @ObservedObject var model: AppModel
    let pending: PendingImport
    @State private var environment: String?
    @State private var showsValues = false
    @State private var problem: String?
    private let guessed: String?
    @Environment(\.dismiss) private var dismiss

    init(model: AppModel, pending: PendingImport) {
        self.model = model
        self.pending = pending
        guessed = model.workspace.project(pending.project)?
            .environment(matching: EnvironmentGuess.guess(from: pending.entries))
        _environment = State(initialValue: guessed)
    }

    var body: some View {
        let project = model.workspace.project(pending.project)
        let plan = project.flatMap { project in
            environment.map { model.workspace.plan(pending.entries, project: project, environment: $0) }
        }
        VStack(alignment: .leading, spacing: 14) {
            Text(pending.entries.count == 1 ? "Import 1 Key" : "Import \(pending.entries.count) Keys").font(.headline)
            Picker("Environment", selection: $environment) {
                if environment == nil { Text("Choose…").tag(String?.none) }
                ForEach(project?.environments ?? [], id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .fixedSize()
            Text(hint).font(.callout).foregroundStyle(.secondary)

            List {
                if let plan {
                    ForEach(plan.rows) { PlanRow(row: $0, showsValues: showsValues) }
                } else {
                    ForEach(pending.entries, id: \.key) { entry in
                        Text(entry.key).font(.system(.body, design: .monospaced))
                    }
                }
            }
            .listStyle(.inset)
            .frame(height: 260)
            .clipShape(Surface.tile)
            .overlay(Surface.tile.strokeBorder(Color.primary.opacity(0.08)))

            HStack {
                Toggle("Show values", isOn: $showsValues).disabled(plan == nil)
                Spacer()
                if let count = plan?.replacedCount, count > 0 {
                    WarningLabel(text: count == 1 ? "1 saved value will change" : "\(count) saved values will change")
                }
            }
            SheetButtons(problem: problem, button: "Import", isDisabled: plan?.changesAnything != true, save: save)
        }
        .padding(20)
        .frame(width: 580)
    }

    private var hint: String {
        guard let environment else { return "Choose which environment these values belong to." }
        return environment == guessed
            ? "Suggested from the pasted values. Change it if that's wrong."
            : "The values will be saved in \(environment)."
    }

    private func save() {
        guard let environment else { return }
        do {
            try model.change {
                try $0.importEntries(pending.entries, project: pending.project, environment: environment)
            }
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

private struct PlanRow: View {
    let row: ImportPlan.Row
    let showsValues: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(row.entry.key).font(.system(.body, design: .monospaced))
                Spacer()
                if let color { Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true) }
                Text(label).font(.caption).foregroundStyle(color == nil ? .secondary : .primary)
            }
            if showsValues {
                if case .replace(let old) = row.change {
                    line("Now", old)
                    line("New", row.entry.value)
                } else if !row.entry.value.isEmpty {
                    line("Value", row.entry.value)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
            SecretText(text: value, isRevealed: true)
        }
        .font(.caption)
    }

    private var label: String {
        switch row.change {
        case .add: return "New"
        case .addEmpty: return "New, no value"
        case .replace: return "Changes"
        case .same: return "No change"
        case .keepExisting: return "Empty here, saved value stays"
        }
    }

    /// Marks the rows that change something.
    private var color: Color? {
        switch row.change {
        case .add: return .green
        case .addEmpty, .replace: return .orange
        case .same, .keepExisting: return nil
        }
    }
}
