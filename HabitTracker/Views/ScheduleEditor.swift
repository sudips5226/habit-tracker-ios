import SwiftUI
import HabitCore

/// Every day, some weekdays, or a number of days a week.
struct ScheduleEditor: View {
    @Binding var schedule: HabitSchedule

    var body: some View {
        Picker("Days", selection: kindBinding) {
            Text("Every day").tag(HabitSchedule.Kind.daily)
            Text("Set days").tag(HabitSchedule.Kind.weekdays)
            Text("Days a week").tag(HabitSchedule.Kind.perWeek)
        }
        .pickerStyle(.segmented)

        switch schedule.kind {
        case .daily:
            EmptyView()
        case .weekdays:
            WeekdayPicker(selection: $schedule.weekdays)
                .padding(.vertical, 2)
        case .perWeek:
            Stepper(schedule.timesPerWeek == 1 ? "Once a week" : "\(schedule.timesPerWeek) days a week",
                    value: $schedule.timesPerWeek, in: 1...6)
        }
    }

    /// Switching to set days starts from Mon, Wed, Fri rather than every day.
    private var kindBinding: Binding<HabitSchedule.Kind> {
        Binding(get: { schedule.kind }, set: { kind in
            var s = schedule
            s.kind = kind
            if kind == .weekdays && (s.weekdays.isEmpty || s.weekdays.count == 7) { s.weekdays = [2, 4, 6] }
            if kind == .perWeek && !(1...6).contains(s.timesPerWeek) { s.timesPerWeek = 4 }
            schedule = s
        })
    }

    static let footer = "Rest days don't break the streak, and a tick on a rest day still counts."
}
