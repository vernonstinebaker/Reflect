import SwiftUI
import Reflect

struct TemplatePickerView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var newTitle = ""
    var selectedTemplate: GraphNote?

    var body: some View {
        VStack(spacing: 0) {
            Text("New Note from Template")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.text)
                .padding(16)
            Divider()

            let templates = TemplateStore.templates(in: appState.store)
            if templates.isEmpty {
                Text("No templates yet. Add markdown files to templates/ in your graph folder.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(templates, id: \.path) { template in
                            templateRow(template)
                        }
                    }
                    .padding(12)
                }
            }
        }
        #if os(macOS)
        .frame(width: 420, height: 320)
        #else
        .presentationDetents([.medium, .large])
        #endif
        .background(Theme.surface)
    }

    private func templateRow(_ template: GraphNote) -> some View {
        Button {
            let title = newTitle.trimmingCharacters(in: .whitespaces)
            if let note = try? TemplateStore.newNote(from: template, title: title, store: appState.store) {
                appState.selectedPath = note.path
                appState.editOnOpenPath = note.path
                appState.viewMode = .notes
            }
            dismiss()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(template.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text(template.source)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(2)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.radiusSm).fill(Theme.surfaceSunken))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
