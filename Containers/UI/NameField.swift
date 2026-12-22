import SwiftUI

/// A name with what is wrong with it underneath.
struct NameField: View {
    var title: LocalizedStringKey = "Name"
    @Binding var name: String
    let prompt: Text
    let problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(title, text: $name, prompt: prompt)
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red)
            }
        }
    }
}
