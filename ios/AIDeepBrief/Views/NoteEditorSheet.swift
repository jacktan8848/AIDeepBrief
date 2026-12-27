import SwiftUI

struct NoteEditorSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let reportFile: String
    let initialQuote: String
    var onSaved: (() -> Void)?

    @State private var quote: String = ""
    @State private var noteText: String = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if !quote.isEmpty {
                    Section("高亮摘录") {
                        Text(quote)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Button("移除摘录", role: .destructive) {
                            quote = ""
                        }
                        .font(.caption)
                    }
                }

                Section("创业灵感 / 批注") {
                    TextEditor(text: $noteText)
                        .frame(minHeight: 140)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("记录灵感")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        Task { await save() }
                    }
                    .bold()
                    .disabled(isSaving || (noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && quote.isEmpty))
                }
            }
            .onAppear {
                quote = initialQuote
            }
        }
    }

    private func save() async {
        isSaving = true
        errorMessage = nil
        do {
            _ = try await store.addNote(
                reportFile: reportFile,
                quote: quote,
                note: noteText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            onSaved?()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }
}
