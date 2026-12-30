import SwiftUI
import UIKit
import CloudKit
import HabitCore

// MARK: - Settings > Buddy

struct BuddyView: View {
    @Environment(AppModel.self) private var model
    @State private var service = BuddyService.shared
    @State private var name = ""
    @State private var confirmStop = false
    @State private var problem: BuddyProblem?

    private var shareable: [Habit] { model.habits.filter { Buddy.blocked($0) == nil } }
    private var healthLinked: [Habit] { model.habits.filter { Buddy.blocked($0) == .health } }
    private var sharedCount: Int { shareable.filter { model.data.buddy.sharedHabits.contains($0.id) }.count }

    var body: some View {
        Form {
            Section {
                Text("You and a buddy, say your partner, see whether the other ticked their habits today. Each of you picks what the other sees, and either of you can stop at any time.")
                    .font(.subheadline)
            }

            if !service.isAvailable {
                Section {
                    Label("Buddy sharing works through iCloud, which this build doesn't have yet. You can pick your habits now, and nothing is sent anywhere.",
                          systemImage: "icloud.slash")
                        .font(.subheadline)
                }
            } else if service.account == .noAccount {
                Section {
                    Label("Sign in to iCloud in the Settings app to use buddy sharing.", systemImage: "icloud.slash")
                }
            }

            Section {
                TextField("Your name", text: $name)
                    .textContentType(.givenName)
                    .onSubmit { model.setBuddyName(name) }
            } header: {
                Text("Your name for your buddy")
            }

            Section {
                ForEach(shareable) { habit in
                    Toggle(isOn: Binding(get: { model.data.buddy.sharedHabits.contains(habit.id) },
                                         set: { model.setShared(habit, $0) })) {
                        Label(habit.name, systemImage: habit.icon)
                    }
                }
                ForEach(healthLinked) { habit in
                    LabeledContent {
                        Text("Stays on this phone")
                    } label: {
                        Label(habit.name, systemImage: habit.icon)
                    }
                    .foregroundStyle(.secondary)
                }
            } header: {
                Text("What your buddy sees")
            } footer: {
                Text("Your buddy sees each habit's name and whether it was done on each of the last 7 days, never amounts, notes or times. Habits linked to Apple Health and the period tracker are never shared. Nothing is shared until you turn a habit on.")
            }

            if service.isAvailable {
                Section {
                    if model.data.buddy.isSharing {
                        Button("Invite or manage people") { Task { await openSharing() } }
                        Button("Stop sharing", role: .destructive) { confirmStop = true }
                    } else {
                        Button("Invite a buddy") { Task { await openSharing() } }
                            .disabled(sharedCount == 0 || service.account != .available)
                    }
                    if service.isWorking { ProgressView() }
                } footer: {
                    if sharedCount == 0, !model.data.buddy.isSharing {
                        Text("Turn on at least one habit to invite someone.")
                    } else {
                        Text("The invitation goes as a link, for example in Messages. Only the person you invite can open it, and only with their own iCloud account. Their ticks update when they open the app.")
                    }
                }

                Section("Your buddies") {
                    if service.buddies.isEmpty {
                        Text("When someone invites you, tap their link and their habits show up here and on Today.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(service.buddies) { buddy in
                        BuddyCardView(card: buddy.card, today: model.today)
                            .swipeActions {
                                Button("Remove", role: .destructive) { Task { await service.leave(buddy) } }
                            }
                    }
                }
            }

            if let problem {
                Section {
                    Text(problem.message).foregroundStyle(.orange)
                    DisclosureGroup("Details") {
                        Text(problem.details).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            } else if let text = service.message {
                Section { Text(text).foregroundStyle(.orange) }
            }
        }
        .navigationTitle("Buddy")
        .navigationBarTitleDisplayMode(.inline)
        .brandHeader("Buddy", subtitle: "See each other's ticks for the day.", systemImage: "person.2.fill")
        .onAppear { name = model.data.buddy.displayName }
        .onDisappear { if name != model.data.buddy.displayName { model.setBuddyName(name) } }
        .task { await model.refreshBuddy() }
        .refreshable { await model.refreshBuddy() }
        .confirmationDialog("Stop sharing your habits?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop sharing", role: .destructive) { Task { await service.stopSharing() } }
        } message: {
            Text("Everyone you invited stops seeing your habits, and your card is deleted from iCloud.")
        }
    }

    private func openSharing() async {
        if name != model.data.buddy.displayName { model.setBuddyName(name) }
        problem = nil
        do {
            let share = try await service.prepareShare(card: model.buddyCard)
            model.setBuddySharing(true)
            if let container = service.cloudContainer {
                CloudSharing.present(share: share, container: container) {
                    // Stopped from Apple's sheet: remove the card too.
                    Task { await service.stopSharing() }
                }
            }
        } catch {
            problem = BuddyProblem(error)
        }
    }
}

/// Apple's sheet for inviting people to a share, managing them, or stopping.
/// Presented with UIKit, since it doesn't sit well inside a SwiftUI sheet.
@MainActor
enum CloudSharing {
    private static var delegate: Delegate?

    static func present(share: CKShare, container: CKContainer, didStop: @escaping () -> Void) {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadOnly]
        let d = Delegate(title: share[CKShare.SystemFieldKey.title] as? String ?? "Tinystride", didStop: didStop)
        delegate = d
        controller.delegate = d
        guard var top = UIApplication.shared.connectedScenes
            .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        controller.popoverPresentationController?.sourceView = top.view
        top.present(controller, animated: true)
    }

    final class Delegate: NSObject, UICloudSharingControllerDelegate {
        let title: String
        let didStop: () -> Void
        init(title: String, didStop: @escaping () -> Void) {
            self.title = title
            self.didStop = didStop
        }
        func itemTitle(for csc: UICloudSharingController) -> String? { title }
        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {}
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) { didStop() }
    }
}

// MARK: - A buddy's card

struct BuddyCardView: View {
    let card: BuddyCard
    let today: String

    private var title: String { card.name.isEmpty ? "Your buddy" : card.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                switch Buddy.freshness(of: card, readerToday: today) {
                case .current:
                    Text("\(card.doneToday) of \(card.plannedToday) today")
                        .font(.subheadline).foregroundStyle(.secondary)
                case .stale:
                    Text("Last updated \(card.updated.formatted(date: .abbreviated, time: .omitted))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if card.habits.isEmpty {
                Text("Nothing shared right now.").font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(card.habits) { habit in
                HStack(spacing: 8) {
                    Image(systemName: habit.icon)
                        .frame(width: 22)
                        .foregroundStyle(HabitColor(rawValue: habit.color)?.swiftUIColor ?? .accentColor)
                    Text(habit.name).lineLimit(1)
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(Array(habit.days.enumerated()), id: \.offset) { _, state in
                            Circle()
                                .fill(fill(state, habit.color))
                                .overlay(Circle().stroke(Color.secondary.opacity(state == .open ? 0.5 : 0), lineWidth: 1))
                                .frame(width: 9, height: 9)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibility(habit))
                }
                .font(.subheadline)
            }
            Text("Updated \(card.updated.formatted(date: .omitted, time: .shortened))")
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }

    private func fill(_ state: BuddyDayState, _ color: String) -> Color {
        switch state {
        case .done: return HabitColor(rawValue: color)?.swiftUIColor ?? .accentColor
        case .rest: return Color.secondary.opacity(0.25)
        case .open, .none: return .clear
        }
    }

    private func accessibility(_ habit: BuddyHabit) -> String {
        let done = habit.days.filter { $0 == .done }.count
        let today = habit.doneToday ? "done today" : "not done yet today"
        return "\(today), \(done) of the last 7 days"
    }
}

/// The buddies section at the bottom of Today. Shows nothing until someone shared with you.
struct BuddyTodaySection: View {
    @Environment(AppModel.self) private var model
    @State private var service = BuddyService.shared

    var body: some View {
        if service.isAvailable, !service.buddies.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Buddies").font(.headline).padding(.horizontal, 4)
                ForEach(service.buddies) { buddy in
                    BuddyCardView(card: buddy.card, today: model.today)
                        .padding()
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(.top, 8)
        }
    }
}
