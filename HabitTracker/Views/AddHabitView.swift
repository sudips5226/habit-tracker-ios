import SwiftUI
import HabitCore

/// Add a habit of your own: a yes/no tick or a count with a daily target.
struct AddHabitView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var input: InputType = .tick
    @State private var goal: Double = 10
    @State private var unit = ""
    @State private var icon = "star.fill"
    @State private var color: HabitColor = .purple
    @State private var schedule = HabitSchedule.daily

    private let icons = ["star.fill", "book.fill", "pills.fill", "leaf.fill", "brain.head.profile",
                         "figure.mind.and.body", "music.note", "pencil", "sun.max.fill", "hand.raised.fill",
                         "phone.down.fill", "cup.and.saucer.fill", "dumbbell.fill", "bicycle", "heart.fill",
                         "sparkles"]

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, e.g. Read 10 pages", text: $name)
                    Picker("Type", selection: $input) {
                        Text("Done or not").tag(InputType.tick)
                        Text("Count").tag(InputType.count)
                    }
                    .pickerStyle(.segmented)
                    if input == .count {
                        Stepper("Daily target: \(Format.compact(goal))", value: $goal, in: 1...1000, step: 1)
                        TextField("Unit, e.g. pages", text: $unit)
                    }
                }

                Section {
                    ScheduleEditor(schedule: $schedule)
                } header: {
                    Text("Days")
                } footer: {
                    Text(ScheduleEditor.footer)
                }

                Section("Icon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(icons, id: \.self) { symbol in
                            Button { icon = symbol } label: {
                                Image(systemName: symbol)
                                    .font(.title3)
                                    .frame(width: 40, height: 40)
                                    .background(icon == symbol ? color.swiftUIColor.opacity(0.25) : Color.clear,
                                                in: Circle())
                                    .foregroundStyle(color.swiftUIColor)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Colour") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                        ForEach(HabitColor.allCases, id: \.self) { c in
                            Button { color = c } label: {
                                Circle()
                                    .fill(c.swiftUIColor)
                                    .frame(width: 32, height: 32)
                                    .overlay(Circle().stroke(Color.primary, lineWidth: color == c ? 3 : 0))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(c.rawValue)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle("New habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        model.addCustomHabit(name: trimmedName, icon: icon, color: color, input: input,
                                             goal: goal, unit: unit.trimmingCharacters(in: .whitespaces),
                                             schedule: schedule)
                        dismiss()
                    }
                    .disabled(trimmedName.isEmpty)
                }
            }
        }
    }
}
