import SwiftUI

/// Kleine farbige Statusanzeige mit Text; Tippen öffnet „System & Synchronisation“.
struct SyncStatusButton: View {
    @Environment(NotesModel.self) private var model
    @State private var open = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let s = model.sync.snapshot
            Button { open = true } label: {
                HStack(spacing: 6) {
                    Circle().fill(SyncHealth.evaluate(s, now: context.date).color).frame(width: 8, height: 8)
                    Text(SyncHealth.label(s, now: context.date)).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
            }
            .accessibilityLabel("Abgleich: \(SyncHealth.label(s, now: context.date))")
        }
        .sheet(isPresented: $open) { SyncDetailView() }
    }
}

extension SyncHealth {
    var color: Color {
        switch self {
        case .good: .green
        case .attention: .yellow
        case .problem: .red
        }
    }
}

struct SyncDetailView: View {
    @Environment(NotesModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var signingIn = false
    @State private var signInError: String?

    private var sync: SyncEngine { model.sync }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Status") {
                        HStack(spacing: 6) {
                            Circle().fill(SyncHealth.evaluate(sync.snapshot, now: .now).color).frame(width: 8, height: 8)
                            Text(SyncHealth.label(sync.snapshot, now: .now))
                        }
                    }
                    LabeledContent("Letzter Abgleich", value: sync.snapshot.lastSuccess.map(format) ?? "–")
                    LabeledContent("Letzter Versuch", value: sync.lastAttempt.map(format) ?? "–")
                    LabeledContent("Ausstehend", value: "\(sync.snapshot.pending)")
                    LabeledContent("Konflikte", value: "\(sync.snapshot.conflicts)")
                    if let error = sync.lastError {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                    }
                    Button {
                        Task { await sync.syncNow() }
                    } label: {
                        HStack { Text("Jetzt abgleichen"); Spacer(); if sync.isSyncing { ProgressView() } }
                    }
                    .disabled(sync.serverHost == nil)
                } header: { Text("Notizen") }

                Section {
                    LabeledContent("Server", value: sync.serverHost ?? "nicht eingerichtet")
                    if sync.serverHost != nil {
                        if let signed = sync.signedInEmail {
                            LabeledContent("Angemeldet", value: signed)
                            Button("Auf diesem iPhone abmelden", role: .destructive) { Task { await sync.signOut() } }
                        } else {
                            TextField("E-Mail", text: $email)
                                .textContentType(.username).keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                            SecureField("Passwort", text: $password).textContentType(.password)
                            Button {
                                signIn()
                            } label: {
                                HStack { Text("Anmelden"); Spacer(); if signingIn { ProgressView() } }
                            }
                            .disabled(email.isEmpty || password.isEmpty || signingIn)
                            if let signInError { Text(signInError).font(.footnote).foregroundStyle(.red) }
                        }
                    }
                } header: { Text("Konto") }
            }
            .navigationTitle("System & Synchronisation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig", systemImage: "checkmark") { dismiss() } }
            }
        }
    }

    private func signIn() {
        signingIn = true
        signInError = nil
        Task {
            do {
                try await sync.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
                password = ""
            } catch {
                signInError = "Anmeldung fehlgeschlagen: \(error.localizedDescription)"
            }
            signingIn = false
        }
    }

    private func format(_ date: Date) -> String {
        date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .standard)
    }
}
