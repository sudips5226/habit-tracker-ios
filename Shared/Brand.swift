import SwiftUI

/// The Bright look (picked Dec 30, 2026), taken from the purple Today header:
/// an indigo-to-violet header, white text on it, pastel cards below.
enum Brand {
    static let indigo = Color(red: 0.255, green: 0.18, blue: 0.69)
    static let violet = Color(red: 0.46, green: 0.22, blue: 0.83)

    static var gradient: LinearGradient {
        LinearGradient(colors: [indigo, violet], startPoint: .top, endPoint: .bottomTrailing)
    }

    /// A soft wash of a colour for a card, a little stronger in dark mode.
    static func wash(_ color: Color, dark: Bool) -> Color { color.opacity(dark ? 0.2 : 0.12) }
}

#if os(iOS)
extension View {
    /// The purple navigation bar with white title and buttons, as on Today.
    func brandBar() -> some View {
        self
            .toolbarBackground(Brand.indigo, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }

    /// For a tab's first screen that opens with a BrandHeader: the bar stays purple
    /// but shows no title, so the name isn't written twice.
    func brandRootBar() -> some View {
        self
            .brandBar()
            .toolbar {
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
            }
    }
}

/// The gradient block that opens a screen: a title, one line under it and an icon.
/// In a List or Form it sits as its own row with no inset or background.
struct BrandHeader: View {
    let title: String
    var subtitle: String?
    var systemImage: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).font(.subheadline).opacity(0.9).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let systemImage, !typeSize.isAccessibilitySize {
                Image(systemName: systemImage)
                    .font(.system(size: 30, weight: .semibold))
                    .frame(width: 58, height: 58)
                    .background(.white.opacity(0.16), in: Circle())
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.gradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// For the first row of a List or Form.
    var asRow: some View {
        self
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
#endif
