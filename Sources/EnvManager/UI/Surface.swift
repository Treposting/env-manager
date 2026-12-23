import SwiftUI

// Liquid Glass on macOS 26 and later, with the closest older look before that. Matches Marquee.
//
// Glass is for controls that float over content: the bar of environments, buttons, the drop
// hint. Content (the lists of keys and logins, form fields) stays plain, and glass is never
// put on glass. The system draws the toolbar, sidebar and sheets.

enum Surface {
    static let tile = RoundedRectangle(cornerRadius: 12, style: .continuous)
}

extension View {
    /// A floating glass surface; a material with a hairline edge before macOS 26.
    @ViewBuilder
    func glassSurface<S: Shape>(_ shape: S) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.12), lineWidth: 1))
        }
    }

    /// A row of controls floating at the top. Content scrolls under it and fades at its edge.
    @ViewBuilder
    func floatingBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        let row = GlassGroup(spacing: 10) { HStack(spacing: 10, content: bar) }
            .controlSize(.large)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        if #available(macOS 26.0, *) {
            safeAreaBar(edge: .top, spacing: 0) { row }
        } else {
            safeAreaInset(edge: .top, spacing: 0) { row.background(.bar) }
        }
    }

    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent).buttonBorderShape(.capsule)
            } else {
                buttonStyle(.glass).buttonBorderShape(.capsule)
            }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }
}

/// Groups glass elements so they render together (macOS 26+).
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// A centered empty state: symbol, title, a line of help and optional actions.
struct EmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title).font(.title3.weight(.semibold))
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            GlassGroup { HStack { actions } }
                .controlSize(.large)
                .glassButtonStyle()
                .padding(.top, 6)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// An orange warning sign with readable text: orange text alone is too faint on white.
struct WarningLabel: View {
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}
