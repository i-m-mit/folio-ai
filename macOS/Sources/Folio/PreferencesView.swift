import SwiftUI
import UniformTypeIdentifiers

struct PreferencesView: View {
    let studio: Studio
    @Binding var appearance: Appearance
    @AppStorage("preferLocal") private var preferLocal = false
    @AppStorage("preferSolo") private var preferSolo = false
    @AppStorage("preferBrief") private var preferBrief = false
    @AppStorage("preferSystem") private var preferSystem = false
    @AppStorage("cloudModel") private var cloudModel = "gpt-4.1-mini"
    @State private var key = ""
    @State private var keyMessage = ""
    @State private var importing = false
    @State private var choosingLibrary = false
    @State private var removing = false

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    ForEach(Appearance.allCases, id: \.self) { choice in
                        Text(choice.rawValue.capitalized).tag(choice)
                    }
                }.pickerStyle(.segmented)
            }
            Section("New podcasts") {
                Label(Lesson.availability, systemImage: "sparkles")
                Toggle("Use Apple Intelligence when available", isOn: Binding(get: { !preferLocal }, set: { preferLocal = !$0 }))
                Toggle("Two hosts when available", isOn: Binding(get: { !preferSolo }, set: { preferSolo = !$0 }))
                Toggle("Deep dive", isOn: Binding(get: { !preferBrief }, set: { preferBrief = !$0 }))
                Toggle("Use Kokoro when installed", isOn: Binding(get: { !preferSystem }, set: { preferSystem = !$0 }))
            }
            Section("Natural voices") {
                VoiceSamples(showSetup: false, studio: studio).frame(maxWidth: .infinity)
                if studio.installed {
                    HStack {
                        Label("Installed · Available offline", systemImage: "checkmark.circle")
                        Spacer()
                        Button("Remove…") { removing = true }.disabled(studio.status != nil)
                    }
                } else if let status = studio.status {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(status)
                        Spacer()
                        Button("Cancel") { studio.cancel() }
                    }
                } else {
                    Text("Download from Hugging Face or choose an existing kokoro folder. Folio verifies the files and keeps a private copy. No book text is sent.").font(.callout)
                    HStack {
                        Button("Download · 312 MB") { studio.install() }.buttonStyle(.borderedProminent)
                        Button("Import voice pack…") { choosingLibrary = false; importing = true }
                    }
                }
            }
            Section("Library") {
                Text("Copy finished episodes from the web studio’s library folder. Originals stay in place.").font(.callout)
                Button("Import web library…") { choosingLibrary = true; importing = true }.disabled(studio.status != nil)
                if let summary = studio.importSummary { Text(summary).foregroundStyle(.secondary) }
            }
            Section("Optional OpenAI lessons") {
                Text("Never selected by default. OpenAI lessons send selected text to OpenAI and incur API charges.").font(.callout)
                TextField("Model", text: $cloudModel)
                SecureField("API key", text: $key)
                HStack {
                    Button("Save in Keychain") { store(key.trimmingCharacters(in: .whitespacesAndNewlines)) }
                        .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Remove key") { store("") }
                    Text(keyMessage).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped).frame(width: 550, height: 650)
        .onChange(of: cloudModel) { _, model in studio.options.model = model }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.folder]) { result in
            do {
                let url = try result.get()
                if choosingLibrary { studio.importLibrary(url) } else { studio.install(folder: url) }
            }
            catch { studio.error = error.localizedDescription }
        }
        .confirmationDialog("Move Folio’s copy of the voice pack to the Trash?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove voices", role: .destructive) { studio.removeVoices() }
        }
    }

    private func store(_ value: String) {
        do {
            try APIKey.set(value)
            keyMessage = value.isEmpty ? "Key removed." : "Key saved."
            key = ""
        } catch { keyMessage = error.localizedDescription }
    }
}
