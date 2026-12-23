import EnvCore
import SwiftUI

/// Asks for one name: a new project, a new environment, or a rename.
struct NamePrompt: Identifiable {
    let id = UUID()
    let title: String
    let button: String
    var initial = ""
    let save: @MainActor (String) throws -> Void
}

struct NamePromptView: View {
    let prompt: NamePrompt
    @State private var name: String
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    init(prompt: NamePrompt) {
        self.prompt = prompt
        _name = State(initialValue: prompt.initial)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(prompt.title).font(.headline)
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            SheetButtons(problem: problem, button: prompt.button,
                         isDisabled: name.trimmingCharacters(in: .whitespaces).isEmpty, save: save)
        }
        .padding(20)
        .frame(width: 360)
    }

    private func save() {
        do {
            try prompt.save(name)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// The bottom of every sheet: what went wrong, Cancel and the main action.
struct SheetButtons: View {
    var problem: String?
    let button: String
    var isDisabled = false
    let save: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            GlassGroup {
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .glassButtonStyle()
                    Button(button, action: save)
                        .keyboardShortcut(.defaultAction)
                        .glassButtonStyle(prominent: true)
                        .disabled(isDisabled)
                }
            }
            .controlSize(.large)
        }
    }
}

/// A question before something is deleted.
struct DeleteQuestion: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let button: String
    let delete: @MainActor (Workspace) throws -> Void
}
