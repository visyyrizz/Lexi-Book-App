import SwiftUI

struct AISettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(GeminiService.preferSpeedKey) private var preferSpeed = true
    @State private var keyInput = ""
    @State private var hasKey = GeminiKey.current != nil
    @State private var isTesting = false
    @State private var status: (text: String, ok: Bool)?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        BackupView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Backup & Restore")
                                Text(backupSummary).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "externaldrive.badge.icloud").foregroundStyle(.orange)
                        }
                    }
                }

                Section("AI") {
                    HStack(spacing: 12) {
                        Image(systemName: hasKey ? "sparkles" : "iphone")
                            .font(.title3).foregroundStyle(.orange)
                            .frame(width: 36, height: 36)
                            .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(hasKey ? "Using Gemini" : "Using on-device AI").font(.headline)
                            Text(hasKey ? "Falls back to on-device AI when offline."
                                        : "Add a Gemini key for clearer explanations.")
                                .font(.caption).foregroundStyle(.secondary)
                            if hasKey, let current = ModelTracker.current {
                                Text("Last lookup: \(ModelTracker.displayName(current)) · limits reset at \(ModelTracker.resetTime)")
                                    .font(.caption).foregroundStyle(.orange)
                            }
                        }
                    }
                }

                Section {
                    SecureField(hasKey ? "Paste a new key to replace it" : "Paste your API key", text: $keyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        Task { await saveKey() }
                    } label: {
                        HStack {
                            Text("Save and Test")
                            if isTesting { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty || isTesting)
                    if let status {
                        Label(status.text, systemImage: status.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(status.ok ? .green : .red)
                    }
                } header: {
                    Text("Gemini API key")
                } footer: {
                    Text("Your key is stored in the iPhone Keychain and never leaves this device except to call Google's Gemini API.")
                }

                Section {
                    Toggle("Prefer faster answers", isOn: $preferSpeed)
                } footer: {
                    Text(preferSpeed
                         ? "Starts with Gemini Flash-Lite, the fastest models. Turn off to start with Gemini Helium, which writes slightly richer explanations but can be slower."
                         : "Starts with Gemini Helium, the highest quality. If it's slow, Lexi moves to the next model after a few seconds.")
                }

                Section {
                    Link(destination: URL(string: "https://aistudio.google.com/api-keys")!) {
                        Label("Get a free key from Google AI Studio", systemImage: "key.fill")
                    }
                } footer: {
                    Text("Sign in with your Google account, tap Create API key, copy it, and paste it above.")
                }

                Section("How Lexi uses Gemini") {
                    Text("When you look up a word, Lexi sends the word, its sentence from your book, and dictionary hints to Gemini. Follow-up questions are sent too.")
                    Text("If a model hits its free limit or is slow, Lexi moves to the next one, then to on-device AI. That's about 1,100 free lookups a day in total. Chat uses the Flash-Lite models.")
                    Text("On Google's free tier, Google may use these requests to improve its products. Nothing else from your library is sent.")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)

                if hasKey {
                    Section {
                        Button("Remove Key", role: .destructive) {
                            GeminiKey.save(nil)
                            hasKey = false
                            status = nil
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private var backupSummary: String {
        guard AutoBackup.isConfigured else { return "Off. Set it up so a reinstall can't lose your words." }
        guard let last = AutoBackup.lastBackup else { return "On · \(AutoBackup.folderName ?? "")" }
        return "Last backup \(last.formatted(.relative(presentation: .named)))"
    }

    private func saveKey() async {
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        isTesting = true
        defer { isTesting = false }
        do {
            try await GeminiService.test(apiKey: key)
            GeminiKey.save(key)
            hasKey = true
            keyInput = ""
            status = ("Key works. Lexi will now use Gemini.", true)
        } catch let error as GeminiService.GeminiError where error.isInvalidKey {
            status = (error.message, false)
        } catch {
            // Saved anyway: the key may be fine and the network just unavailable.
            GeminiKey.save(key)
            hasKey = true
            keyInput = ""
            status = ("Saved, but couldn't reach Gemini: \(error.localizedDescription)", false)
        }
    }
}
