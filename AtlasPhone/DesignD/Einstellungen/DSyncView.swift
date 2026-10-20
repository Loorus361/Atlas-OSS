import SwiftUI

/// Abgleich und Konto in Papier.
struct DSyncView: View {
    @Environment(NotesModel.self) private var notes
    @Environment(DNavigation.self) private var nav

    var body: some View {
        let conflicts = notes.notes.filter { $0.conflict != nil }
        List {
            DSyncStatusSection(sync: notes.sync)
            if !conflicts.isEmpty {
                Section("Konflikte") {
                    ForEach(conflicts) { note in
                        Button { nav.present(.conflict(note.id)) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Paper.overdue)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(note.title.isEmpty ? "Notiz" : note.title)
                                        .foregroundStyle(Paper.ink)
                                    if let conflict = note.conflict {
                                        Text(NoteDateFormat.conflictTitle(conflict))
                                            .font(.footnote).foregroundStyle(Paper.secondary)
                                    }
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold)).foregroundStyle(Paper.arrow)
                            }
                            .frame(minHeight: 44).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .listRowBackground(Paper.card)
            }
            DSyncAccountSection(sync: notes.sync)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Paper.background)
        .foregroundStyle(Paper.ink)
        .tint(Paper.ink)
        .navigationTitle("Abgleich")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Der Zeitgeber aktualisiert nur die zeitabhängige Statuskarte.
private struct DSyncStatusSection: View {
    let sync: SyncEngine

    var body: some View {
        Section {
            TimelineView(.periodic(from: .now, by: 15)) { context in
                let snapshot = sync.snapshot
                VStack(alignment: .leading, spacing: 8) {
                    Text("Status").font(.subheadline).foregroundStyle(Paper.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(DSyncStateRow.color(SyncHealth.evaluate(snapshot, now: context.date)))
                            .frame(width: 10, height: 10).accessibilityHidden(true)
                        Text(SyncHealth.label(snapshot, now: context.date))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .monospacedDigit()
            }
            DSyncValueRow(title: "Letzter Abgleich", value: sync.snapshot.lastSuccess.map(format) ?? "–")
            DSyncValueRow(title: "Letzter Versuch", value: sync.lastAttempt.map(format) ?? "–")
            DSyncValueRow(title: "Ausstehend", value: "\(sync.snapshot.pending)")
            DSyncValueRow(title: "Konflikte", value: "\(sync.snapshot.conflicts)")
            if sync.snapshot.connection != .notConfigured {
                Button {
                    Task { await sync.syncNow() }
                } label: {
                    HStack(spacing: 12) {
                        Text("Jetzt abgleichen").fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if sync.isSyncing { ProgressView().tint(Paper.ink) }
                    }
                    .frame(minHeight: 44)
                }
            }
        } header: {
            Text("Notizen")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if sync.snapshot.connection == .notConfigured {
                    Text("Nur lokal: Notizen bleiben auf diesem iPhone. Es ist kein Server eingerichtet.")
                        .foregroundStyle(Paper.secondary)
                }
                if let error = sync.lastError {
                    Text(error).foregroundStyle(Paper.overdue)
                }
            }
            .font(.footnote).fixedSize(horizontal: false, vertical: true)
        }
        .listRowBackground(Paper.card)
    }

    private func format(_ date: Date) -> String {
        date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .standard)
    }
}

/// Kontozustand und Anmeldung bleiben an die vorhandene Serverkonfiguration gebunden.
private struct DSyncAccountSection: View {
    let sync: SyncEngine
    @State private var email = ""
    @State private var password = ""
    @State private var signingIn = false
    @State private var signInError: String?

    var body: some View {
        Section {
            if sync.usesICloud {
                DSyncValueRow(title: "Abgleich", value: "iCloud")
                Text("Verwendet das iCloud-Konto, mit dem dieses iPhone angemeldet ist.")
                    .font(.footnote).foregroundStyle(Paper.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
            DSyncValueRow(title: "Server", value: sync.serverHost ?? "nicht eingerichtet")
            if sync.serverHost != nil {
                if let signed = sync.signedInEmail {
                    DSyncValueRow(title: "Angemeldet", value: signed)
                    Button(role: .destructive) {
                        Task { await sync.signOut() }
                    } label: {
                        Text("Auf diesem iPhone abmelden")
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .foregroundStyle(Paper.overdue).tint(Paper.overdue)
                } else {
                    TextField("E-Mail", text: $email)
                        .textContentType(.username).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .frame(minHeight: 44)
                    SecureField("Passwort", text: $password).textContentType(.password)
                        .frame(minHeight: 44)
                    Button(action: signIn) {
                        HStack(spacing: 12) {
                            Text("Anmelden").fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            if signingIn { ProgressView().tint(Paper.ink) }
                        }
                        .frame(minHeight: 44)
                    }
                    .disabled(email.isEmpty || password.isEmpty || signingIn)
                    if let signInError {
                        Text(signInError).font(.footnote).foregroundStyle(Paper.overdue)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            }
        } header: {
            Text("Konto")
        }
        .listRowBackground(Paper.card)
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
}

/// Lange Werte stehen unter ihrer Beschriftung und können vollständig umbrechen.
private struct DSyncValueRow: View {
    let title: String
    let value: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(title).fixedSize()
                Spacer(minLength: 8)
                Text(value).foregroundStyle(Paper.secondary).fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text(value).foregroundStyle(Paper.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .monospacedDigit()
    }
}
