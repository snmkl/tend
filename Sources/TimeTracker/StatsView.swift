//
//  StatsView.swift
//  Tend
//
//  Month and year summaries. Shown in place of the popover's home content so the
//  daily surface stays small; [back] (or Esc) returns.
//

import SwiftUI

struct StatsPageView: View {
    @ObservedObject var calendarManager: CalendarManager
    let onBack: () -> Void

    @State private var tab: StatsTab = .month
    @StateObject private var keys = KeyMonitor()

    private enum StatsTab { case month, year }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Button(action: onBack) {
                    Text("back")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.bTextDim)
                }
                .buttonStyle(.plain)
                .help("Back  esc")

                tabButton("MONTH", .month)
                tabButton("YEAR", .year)

                Spacer()
            }

            Rectangle()
                .fill(Color.bBorder)
                .frame(height: 1)
                .padding(.vertical, 8)

            // Ideal height, not the popover's proposal — otherwise a tall month
            // matrix gets compressed and the last week is cut off.
            Group {
                switch tab {
                case .month: WeeklySummaryView(calendarManager: calendarManager)
                case .year:  YearView(calendarManager: calendarManager)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .onAppear {
            keys.onKey = handleKey
            keys.start()
        }
        .onDisappear { keys.stop() }
    }

    /// Tab switching; the month and year views own the arrow keys themselves.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "m": tab = .month; return true
        case "y": tab = .year;  return true
        default:  return false
        }
    }

    private func tabButton(_ title: String, _ target: StatsTab) -> some View {
        Button(action: { tab = target }) {
            Text(tab == target ? "[\(title)]" : title)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(tab == target ? .bText : .bTextDim)
        }
        .buttonStyle(.plain)
    }
}
