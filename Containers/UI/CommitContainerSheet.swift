import SwiftUI

struct CommitContainerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: ContainerStore
    let container: Container

    @State private var reference = ""
    @State private var isSaving = false
    @State private var error: String?

    var body: some View {
        TitledSheet(Text("Save as Image")) {
            Form {
                Section {
                    TextField("Image Name", text: $reference)
                } footer: {
                    Text("Saves the container’s current files as a new image. Volumes and other mounted folders aren’t included.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .disabled(isSaving)
            .errorBar(error)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isSaving) }
                ToolbarItem(placement: .confirmationAction) {
                    WorkingButton("Save", while: "Saving…", isWorking: isSaving) { Task { await save() } }
                        .disabled(reference.isEmpty || isSaving)
                }
            }
        }
        .frame(width: 460, height: 280)
        .interactiveDismissDisabled(isSaving)
        .onAppear { reference = "\(container.id):snapshot" }
    }

    private func save() async {
        isSaving = true
        error = nil
        do {
            try await store.commit(container, to: ImageName.withDefaultTag(reference))
            dismiss()
        } catch {
            self.error = (error as? RuntimeError)?.localizedMessage ?? error.localizedDescription
            isSaving = false
        }
    }
}
