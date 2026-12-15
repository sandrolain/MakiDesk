import MakiShared
import SwiftUI
import MakiDockerCore

func dockerTableHeader(_ title: String, theme: DockerUITheme) -> Text {
    Text(title)
        .font(.callout.weight(.medium))
        .foregroundStyle(theme.text)
}

extension View {
    /// The search/filter/actions strip above a resource table: one height,
    /// one inset and a hairline below, shared by Images, Volumes and Networks.
    func dockerListToolbar(theme: DockerUITheme) -> some View {
        self
            .frame(height: 36)
            .padding(.horizontal, MakiDesign.Spacing.loose)
            .frame(maxWidth: .infinity)
            .background(theme.surface)
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.border.opacity(0.5)).frame(height: 1)
            }
    }
}

struct DockerSectionSearch: View {
    @Binding var text: String
    let placeholder: String
    let theme: DockerUITheme

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.subtext)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .accessibilityLabel(placeholder)
                .help(placeholder)
            if text.isEmpty == false {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.subtext)
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, MakiDesign.Spacing.regular)
        .frame(minWidth: 130, maxWidth: 230)
        .frame(height: 26)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: MakiDesign.Radius.field, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: MakiDesign.Radius.field, style: .continuous)
                .stroke(theme.border.opacity(0.7), lineWidth: 1)
        }
    }
}
