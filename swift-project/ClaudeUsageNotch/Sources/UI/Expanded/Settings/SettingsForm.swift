import SwiftUI

/// A sentence-case header over a group of rows, with optional explanatory text
/// below.
struct SettingsSection<Content: View>: View {
    let title: String
    /// Validation message shown under the group. Nil when the group is valid.
    var footer: String?
    @ViewBuilder let content: () -> Content

    init(_ title: String,
         footer: String? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Theme.settingsSectionFont)
                .foregroundColor(Theme.labelSecondary)

            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)

            if let footer {
                Text(footer)
                    .font(Theme.settingsCaptionFont)
                    .foregroundColor(Theme.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One row: leading label (plus optional caption), trailing control, uniform
/// minimum height. Reads `isEnabled` so a disabled row's text drops to the
/// tertiary label color without the caller applying opacity to every subview.
struct SettingsRow<Control: View>: View {
    @Environment(\.isEnabled) private var isEnabled

    let title: String
    var caption: String?
    var icon: String?
    var iconTint: Color?
    var indented: Bool
    @ViewBuilder let control: () -> Control

    init(_ title: String,
         caption: String? = nil,
         icon: String? = nil,
         iconTint: Color? = nil,
         indented: Bool = false,
         @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.caption = caption
        self.icon = icon
        self.iconTint = iconTint
        self.indented = indented
        self.control = control
    }

    var body: some View {
        HStack(spacing: 8) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundColor(isEnabled ? (iconTint ?? Theme.labelSecondary) : Theme.labelTertiary)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Theme.settingsRowFont)
                    .foregroundColor(isEnabled ? Theme.labelPrimary : Theme.labelTertiary)
                if let caption {
                    Text(caption)
                        .font(Theme.settingsCaptionFont)
                        .foregroundColor(isEnabled ? Theme.labelSecondary : Theme.labelTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            control()
        }
        .padding(.leading, indented ? Theme.settingsRowIndent : 0)
        .padding(.vertical, Theme.settingsRowPaddingV)
        .frame(minHeight: Theme.settingsRowMinHeight)
    }
}
