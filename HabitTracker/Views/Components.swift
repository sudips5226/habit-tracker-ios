import SwiftUI
import HabitCore

extension Habit {
    var tint: Color { HabitColor(rawValue: color)?.swiftUIColor ?? .accentColor }
}

extension HabitColor {
    var swiftUIColor: Color {
        switch self {
        case .green: return .green
        case .blue: return .blue
        case .orange: return .orange
        case .teal: return .teal
        case .purple: return .purple
        case .pink: return .pink
        case .yellow: return .yellow
        case .red: return .red
        case .indigo: return .indigo
        case .mint: return .mint
        }
    }
}

/// A progress ring with the habit's icon in the middle.
struct ProgressRing: View {
    var fraction: Double
    var tint: Color
    var icon: String
    var size: CGFloat = 52
    var lineWidth: CGFloat = 6
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var complete: Bool { fraction >= 1 }

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(fraction, 0.001))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.7), value: fraction)
            Image(systemName: complete ? "checkmark" : icon)
                .font(.system(size: size * 0.34, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
        }
        .frame(width: size, height: size)
        .modifier(PopOnComplete(complete: complete, tint: tint, enabled: !reduceMotion))
        .accessibilityHidden(true)
    }
}

/// Seven small buttons for picking the days a reminder runs on.
struct WeekdayPicker: View {
    @Binding var selection: Set<Int>
    private let symbols = Calendar.current.veryShortWeekdaySymbols   // index 0 = Sunday

    private var order: [Int] {
        let first = Calendar.current.firstWeekday   // 1 = Sunday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(order, id: \.self) { day in
                let on = selection.contains(day)
                Button {
                    if on {
                        if selection.count > 1 { selection.remove(day) }
                    } else {
                        selection.insert(day)
                    }
                } label: {
                    Text(symbols[day - 1])
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(on ? Color.accentColor : Color.secondary.opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(on ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

extension TimeOfDay {
    /// For DatePicker: today at this time.
    var date: Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    init(date: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        self.init(c.hour ?? 0, c.minute ?? 0)
    }
}

/// A sheet for typing a number (steps by hand, minutes, a count).
struct AmountSheet: View {
    var title: String
    var unit: String
    var initial: Double
    var onSave: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    TextField("0", text: $text)
                        .keyboardType(.decimalPad)
                        .focused($focused)
                        .font(.title2.monospacedDigit())
                    if !unit.isEmpty {
                        Text(unit).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let cleaned = text.replacingOccurrences(of: ",", with: ".")
                        onSave(Double(cleaned) ?? 0)
                        dismiss()
                    }
                }
            }
            .onAppear {
                text = initial > 0 ? Format.compact(initial) : ""
                focused = true
            }
        }
        .presentationDetents([.height(220)])
    }
}

/// A sheet for the one-line note on a habit (e.g. what you ate).
struct NoteSheet: View {
    var title: String
    var initial: String
    var onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("One line", text: $text, axis: .vertical)
                    .lineLimit(1...3)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(text)
                        dismiss()
                    }
                }
            }
            .onAppear { text = initial }
        }
        .presentationDetents([.height(240)])
    }
}

/// A short pop when a habit is completed. Skipped when Reduce Motion is on.
struct PopOnComplete: ViewModifier {
    let complete: Bool
    let tint: Color
    let enabled: Bool
    @State private var scale: CGFloat = 1
    @State private var ripple: CGFloat = 1
    @State private var rippleOpacity: Double = 0

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale)
            .background(
                Circle()
                    .stroke(tint, lineWidth: 3)
                    .scaleEffect(ripple)
                    .opacity(rippleOpacity)
            )
            .onChange(of: complete) { _, now in
                guard enabled, now else { return }
                ripple = 1
                rippleOpacity = 0.6
                withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { scale = 1.12 }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7).delay(0.15)) { scale = 1 }
                withAnimation(.easeOut(duration: 0.6)) {
                    ripple = 1.6
                    rippleOpacity = 0
                }
            }
    }
}
