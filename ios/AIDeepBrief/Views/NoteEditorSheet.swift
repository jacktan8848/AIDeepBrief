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
            ZStack {
                EditorialTheme.paper.ignoresSafeArea()

                Form {
                    if !quote.isEmpty {
                        Section {
                            HStack(alignment: .top, spacing: 10) {
                                Rectangle()
                                    .fill(EditorialTheme.accent)
                                    .frame(width: 3)
                                    .cornerRadius(2)
                                Text(quote)
                                    .font(.system(size: 14))
                                    .foregroundColor(EditorialTheme.inkSecondary)
                                    .lineSpacing(4)
                            }
                            .padding(.vertical, 4)

                            Button("移除摘录", role: .destructive) {
                                quote = ""
                            }
                            .font(.caption)
                        } header: {
                            Text("原文摘录")
                        }
                        .listRowBackground(EditorialTheme.surface)
                    }

                    Section {
                        TextEditor(text: $noteText)
                            .font(.system(size: 15))
                            .foregroundColor(EditorialTheme.ink)
                            .frame(minHeight: 150)
                            .scrollContentBackground(.hidden)
                    } header: {
                        Text("批注与创业灵感")
                    }
                    .listRowBackground(EditorialTheme.surface)

                    if let errorMessage {
                        Section {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(EditorialTheme.danger)
                        }
                        .listRowBackground(EditorialTheme.surface)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("记录摘录灵感")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundColor(EditorialTheme.inkSecondary)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        Task { await save() }
                    }
                    .fontWeight(.semibold)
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
