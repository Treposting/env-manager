import AppKit
import SwiftUI

enum Clipboard {
    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    /// Copies a secret, marked so clipboard managers don't keep it.
    static func copySecret(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.declareTypes([.string, concealed], owner: nil)
        pasteboard.setString(text, forType: .string)
        pasteboard.setString("", forType: concealed)
    }

    static var text: String? { NSPasteboard.general.string(forType: .string) }
}

/// Copies a secret and shows a checkmark for a moment.
struct CopyButton: View {
    let label: String
    let text: String
    @State private var copied = false

    var body: some View {
        Button {
            Clipboard.copySecret(text)
            copied = true
            runAfter(1.5) { copied = false }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc").frame(width: 18)
        }
        .buttonStyle(.borderless)
        .disabled(text.isEmpty)
        .help(copied ? "Copied" : label)
        .accessibilityLabel(copied ? "Copied" : label)
    }
}

struct RevealButton: View {
    let name: String
    @Binding var isRevealed: Bool

    var body: some View {
        Button { isRevealed.toggle() } label: {
            Image(systemName: isRevealed ? "eye.slash" : "eye").frame(width: 18)
        }
        .buttonStyle(.borderless)
        .help(isRevealed ? "Hide \(name)" : "Show \(name)")
        .accessibilityLabel(isRevealed ? "Hide \(name)" : "Show \(name)")
    }
}

/// A saved secret on one line: dots until it's shown. The dots don't give away its length.
struct SecretText: View {
    let text: String
    let isRevealed: Bool

    var body: some View {
        if isRevealed {
            Text(text.replacingOccurrences(of: "\n", with: "⏎"))
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        } else {
            Text("••••••••••")
                .foregroundStyle(.secondary)
                .accessibilityLabel("Hidden")
        }
    }
}

/// Edits a secret. One that's already saved stays hidden until the user asks to see it.
struct SecretField: View {
    let name: String
    @Binding var text: String
    @State private var isHidden: Bool

    init(name: String, text: Binding<String>) {
        self.name = name
        _text = text
        _isHidden = State(initialValue: !text.wrappedValue.isEmpty)
    }

    var body: some View {
        HStack {
            if isHidden {
                SecretText(text: text, isRevealed: false)
                Spacer()
                Button("Show and Edit") { isHidden = false }
                    .glassButtonStyle()
                    .accessibilityLabel("Show and edit \(name)")
            } else {
                TextField(name, text: $text, prompt: Text("No value"), axis: .vertical)
                    .labelsHidden()
                    .lineLimit(1...6)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
            }
        }
        .frame(minHeight: 24)
    }
}
