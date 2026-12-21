import SwiftUI

struct NoteEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var noteText: String
    var onSave: (String) -> Void

    @State private var draft = ""

    var body: some View {
        NavigationStack {
            TextEditor(text: $draft)
                .font(.body.monospaced())
                .padding()
                .navigationTitle("Edit Note")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            noteText = draft
                            onSave(draft)
                            dismiss()
                        }
                        .bold()
                    }
                }
                .onAppear { draft = noteText }
        }
    }
}
