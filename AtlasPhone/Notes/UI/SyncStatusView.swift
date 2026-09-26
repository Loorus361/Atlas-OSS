import SwiftUI

/// Farbpunkt ohne Hintergrund; Text nur, wenn etwas nicht stimmt. Tippen öffnet „System & Synchronisation“.
/// Als `ToolbarItem` mit `.sharedBackgroundVisibility(.hidden)` einsetzen, damit kein Glas-Knopf entsteht.
struct SyncStatusButton: View {
    @Environment(NotesModel.self) private var model
    @State private var open = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let s = model.sync.snapshot
            Button { open = true } label: {
                HStack(spacing: 6) {
                    Circle().fill(SyncHealth.evaluate(s, now: context.date).color).frame(width: 9, height: 9)
                    if let text = Self.shortText(s) {
                        Text(text).font(.footnote).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    }
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Abgleich: \(SyncHealth.label(s, now: context.date))")
        }
        .sheet(isPresented: $open) { SyncDetailView() }
    }

    /// Kurzer Hinweis nur bei echten Problemen. Mit Verbindung ist „ausstehend“ normales kurzes Warten
    /// aufs Hochladen (gelber Punkt genügt); Einzelheiten stehen in der Detailansicht.
    private static func shortText(_ s: SyncSnapshot) -> String? {
        if s.conflicts > 0 { return s.conflicts == 1 ? "1 Konflikt" : "\(s.conflicts) Konflikte" }
        switch s.connection {
        case .reachable: return nil
        case .offline: return "Offline"
        case .failing: return "Gestört"
        case .signedOut: return "Abgemeldet"
        case .notConfigured: return "Nur lokal"
        }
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
