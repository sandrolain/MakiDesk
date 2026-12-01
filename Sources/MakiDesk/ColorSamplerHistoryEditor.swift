import AppKit
import ColorSelector
import SwiftUI

/// Edits recent screen samples without changing the saved clipboard entries.
/// A copied edit becomes a new recent color in the sampler's session history.
struct ColorSamplerHistoryEditor: View {
    @Environment(\.paletteTheme) private var theme
    @Bindable var controller: ColorSamplerController
    @State private var editedColor: Color?

    private var swatchColors: [NSColor] {
        controller.recentColors.map { color in
            NSColor(srgbRed: CGFloat(color.color.red) / 255,
                    green: CGFloat(color.color.green) / 255,
                    blue: CGFloat(color.color.blue) / 255,
                    alpha: CGFloat(color.color.alpha) / 255)
        }
    }

    private var editedHex: String? {
        editedColor.flatMap(SampledColor.init(color:))?.hex
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ColorSelector("Edit color", selection: $editedColor)
                    .showsAlpha(false)
                    .environment(\.swatchColors, swatchColors)
                    .accessibilityLabel("Edit selected color")
                    .disabled(controller.recentColors.isEmpty)

                if let editedHex {
                    Text(editedHex)
                        .font(MakiType.meta.monospaced())
                        .foregroundStyle(theme.text)
                } else {
                    Text("Choose a recent color")
                        .font(MakiType.meta)
                        .foregroundStyle(theme.subtext)
                }

                Spacer(minLength: 4)

                Button("Copy") {
                    guard let editedColor else { return }
                    controller.copyEditedColor(editedColor)
                }
                .disabled(editedColor == nil)
            }

            if controller.recentColors.isEmpty {
                Text("Sample a color from the screen to add it here.")
                    .font(MakiType.meta)
                    .foregroundStyle(theme.subtext)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(controller.recentColors) { recent in
                            Button {
                                editedColor = recent.color.swiftUIColor
                            } label: {
                                HStack(spacing: 6) {
                                    RoundedRectangle(cornerRadius: MakiRadius.chip)
                                        .fill(recent.color.swiftUIColor)
                                        .frame(width: 14, height: 14)
                                        .overlay(RoundedRectangle(cornerRadius: MakiRadius.chip)
                                            .stroke(theme.border, lineWidth: 1))
                                    Text(recent.color.hex)
                                        .font(MakiType.micro)
                                        .foregroundStyle(theme.text)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 5)
                                .background(theme.surface,
                                            in: RoundedRectangle(cornerRadius: MakiRadius.control))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Edit color \(recent.color.hex)")
                            .help("Edit \(recent.color.hex)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)

                HStack {
                    Text("Recent samples · this session")
                        .font(MakiType.micro)
                        .foregroundStyle(theme.subtext)
                    Spacer()
                    Button("Clear samples") {
                        controller.clearRecentColors()
                        editedColor = nil
                    }
                        .font(MakiType.micro)
                        .disabled(controller.recentColors.isEmpty)
                }
            }
        }
        .onAppear(perform: selectMostRecentIfNeeded)
        .onChange(of: controller.recentColors) { _, _ in selectMostRecentIfNeeded() }
    }

    private func selectMostRecentIfNeeded() {
        guard let recent = controller.recentColors.first else {
            editedColor = nil
            return
        }
        guard editedColor == nil else { return }
        editedColor = recent.color.swiftUIColor
    }
}

private extension SampledColor {
    var swiftUIColor: Color {
        Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255,
              blue: Double(blue) / 255, opacity: Double(alpha) / 255)
    }
}
