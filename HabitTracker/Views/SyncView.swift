import SwiftUI
import AuthenticationServices
import HabitCore

/// Settings > Sync: signing in to keep an iPhone and an Android phone the same. Entirely optional.
struct SyncView: View {
    @State private var sync = Syncing.shared
    @State private var asking: Ask?
    @State private var typing = false
    @State private var showCode = AppModel.screenshotScreen == "synccode"
    @State private var nonce = ""
    @Environment(\.webAuthenticationSession) private var web
    @Environment(\.colorScheme) private var scheme

    private enum Ask: String, Identifiable { case delete, off; var id: String { rawValue } }

    var body: some View {
        Form {
            if let note = sync.status.note {
                Section {
                    Text(note)
                    if sync.status.stopped { Button("OK") { Task { await sync.dismiss() } } }
                }
            }
            if sync.isOn { signedIn } else { signedOut }
        }
        .navigationTitle("Sync")
        .navigationBarTitleDisplayMode(.inline)
        .brandBar()
        .navigationDestination(isPresented: $showCode) { SyncCodeView() }
        .sheet(isPresented: $typing) { TypeCodeView() }
        .confirmationDialog(asking == .off ? "Stop syncing medicines and Cycle?" : "Delete the account?",
                            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { ask in
            switch ask {
            case .delete: Button("Delete account", role: .destructive) { Task { await sync.deleteAccount() } }
            case .off: Button("Stop syncing them", role: .destructive) { Task { await sync.turnOffPrivate() } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { ask in
            switch ask {
            case .delete: Text("This removes the account and its synced copy from the server for good, and your other phone stops syncing. Everything stays on both phones.")
            case .off: Text("The locked copy is removed from the server and your other phone stops syncing them too. Each phone keeps what it has.")
            }
        }
    }

    // MARK: Signed out

    @ViewBuilder private var signedOut: some View {
        Section {
            Button {
                Task {
                    await sync.signInWithGoogle { try await web.authenticate(using: $0, callbackURLScheme: SyncServer.scheme, preferredBrowserSession: .shared) }
                }
            } label: {
                Text("Continue with Google")
                    .font(.system(size: 19, weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: 10).fill(scheme == .dark ? .white : .black))
                    .foregroundStyle(scheme == .dark ? .black : .white)
            }
            .buttonStyle(.plain)
            if Syncing.hasApple {
                SignInWithAppleButton(.continue) { request in
                    nonce = SyncClient.newVerifier()
                    request.requestedScopes = [.email]
                    request.nonce = SyncClient.sha256(nonce)
                } onCompletion: { result in
                    guard case .success(let answer) = result, let id = answer.credential as? ASAuthorizationAppleIDCredential,
                          let token = id.identityToken else { return }
                    Task { await sync.signInWithApple(token: String(decoding: token, as: UTF8.self), nonce: nonce) }
                }
                .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                .id(scheme)   // the button keeps its first colour otherwise
                .frame(height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            if sync.busy { ProgressView().frame(maxWidth: .infinity) }
        } header: {
            Text("Your iPhone and Android phone")
        } footer: {
            Text("Your habits, ticks, water and goals stay the same on both. For an Android phone, choose Google, with the same account on each phone. Steps, exercise minutes and sleep stay on the phone that counted them.")
        }
        .disabled(sync.busy)
        .listRowSeparator(.hidden)
        Section {} footer: {
            Text("You don't need this to use the app. If you sign in, the app keeps your email address and a copy of what you sync on its server in India. Medicines and Cycle are left out unless you turn them on, and are then locked so only your own phones can read them. You can delete all of it here at any time.")
        }
    }

    // MARK: Signed in

    @ViewBuilder private var signedIn: some View {
        Section {
            LabeledContent("Signed in", value: sync.status.name ?? "")
            LabeledContent("Last synced") {
                if let at = sync.status.lastSync {
                    if Date().timeIntervalSince(at) < 60 { Text("Just now") } else { Text(at, format: .relative(presentation: .named)) }
                } else { Text("Not yet") }
            }
            Button {
                Task { await sync.syncNow() }
            } label: {
                HStack {
                    Label("Sync now", systemImage: "arrow.triangle.2.circlepath")
                    if sync.busy { Spacer(); ProgressView() }
                }
            }
        } header: {
            Text("Account")
        } footer: {
            Text("Syncs when you open the app and after each change. Without internet everything works as usual and syncs later.")
        }
        .disabled(sync.busy)
        Section {
            Toggle(isOn: Binding(get: { sync.status.includePrivate }, set: { on in
                guard on else { asking = .off; return }
                Task {
                    switch await sync.turnOnPrivate() {
                    case .on: showCode = true
                    case .needsCode, .wrongCode: typing = true
                    case .failed: break   // the note says why
                    }
                }
            })) {
                Label("Sync medicines and Cycle", systemImage: "lock")
            }
            if sync.status.includePrivate {
                Button { showCode = true } label: { Label("Show the code", systemImage: "key") }
            }
        } header: {
            Text("Medicines and Cycle")
        } footer: {
            Text("Off until you turn it on. They're locked on this iPhone before they're sent, with a code that only your phones have, so nobody else can read them, not even the app's maker. Your other phone asks for the code once. Days that came from Apple Health are never sent.")
        }
        .disabled(sync.busy)
        Section {
            Button("Sign out") { Task { await sync.signOut() } }
            Button("Delete account", role: .destructive) { asking = .delete }
        } footer: {
            Text("Signing out stops syncing on this iPhone. Everything on this iPhone stays, also if you delete the account.")
        }
        .disabled(sync.busy)
    }
}

/// The code that opens medicines and Cycle on the other phone.
struct SyncCodeView: View {
    @State private var sync = Syncing.shared

    var body: some View {
        Form {
            if let code = sync.status.code {
                let groups = SyncLock.pretty(code).split(separator: " ").map(String.init)
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(groups.prefix(2).joined(separator: "  "))
                        Text(groups.dropFirst(2).joined(separator: "  "))
                    }
                    .font(.system(.title, design: .monospaced).weight(.semibold))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(code.map(String.init).joined(separator: " "))
                } footer: {
                    Text("On your other phone, open Settings, Sync, turn on medicines and Cycle, and type this code. You only do it once.")
                }
                Section {} footer: {
                    Text("Keep it to yourself: with your account it opens your medicines and Cycle. It has no O, I, L or U, so a round letter is always a zero. It stays here for as long as they sync. If you lose both phones and the code, the synced copy of them can't be opened again.")
                }
            } else {
                Text("Medicines and Cycle aren't syncing.")
            }
        }
        .navigationTitle("Your code")
        .navigationBarTitleDisplayMode(.inline)
        .brandBar()
    }
}

/// Asked for once on the second phone.
struct TypeCodeView: View {
    @State private var sync = Syncing.shared
    @State private var text = ""
    @State private var wrong = false
    @State private var starting = false
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var complete: Bool { text.filter { $0.isLetter || $0.isNumber }.count == 20 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("20 letters and numbers", text: $text)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .onChange(of: text) { wrong = false }
                    if wrong { Text("That code doesn't open them. Check it on your other phone and try again.").foregroundStyle(.red) }
                    else if let note = sync.status.note { Text(note).foregroundStyle(.red) }
                } header: {
                    Text("The code from your other phone")
                } footer: {
                    Text("There, open Settings, Sync, Show the code. Spaces and small letters don't matter.")
                }
                Section {
                    Button("I don't have the code") { starting = true }
                }
            }
            .disabled(sync.busy)
            .navigationTitle("Type the code")
            .brandBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.foregroundStyle(.white) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Task {
                            switch await sync.turnOnPrivate(text) {
                            case .on: dismiss()
                            case .needsCode, .wrongCode: wrong = true
                            case .failed: break
                            }
                        }
                    }
                    .disabled(!complete || sync.busy)
                }
            }
            .confirmationDialog("Start again with a new code?", isPresented: $starting, titleVisibility: .visible) {
                Button("Start again", role: .destructive) { Task { await sync.startPrivateOver(); dismiss() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The locked copy is removed from the server and this iPhone makes a new one with its own medicines and Cycle. Your other phone keeps what it has, stops syncing them, and asks for the new code when you turn them on there.")
            }
            .onAppear { focused = true }
        }
    }
}
