import SwiftUI
import Backbone

extension EnvironmentValues {
    @Entry var metroReports: [MetroServiceReport] = []
}

/// Single information monitor, MLIT example 4-1-33. Both languages
/// remain on the board while the station header changes language.
struct GinzaServiceInformation: View {
    struct Row {
        let line: LocalizedText
        let section: LocalizedText?
        let direction: LocalizedText?
        let status: LocalizedText
        let cause: LocalizedText?

        var cells: [LocalizedText?] { [line, section, direction, status, cause] }
    }

    static func rows(_ reports: [MetroServiceReport], at date: Date,
                     journey: Journey, state: TrainPositionState) -> [Row] {
        let active = MetroServiceReport.active(reports, at: date)
        var result: [Row] = active.compactMap { report in
            guard let line = StaticTrainData.line(withId: report.lineID, on: date)?.trainLine,
                  let status = report.disruption else { return nil }
            return Row(line: LocalizedText(ja: line.name, en: line.nameEn), section: report.section,
                       direction: report.direction, status: status, cause: report.cause)
        }
        // A journey delay applies only to this train. Never promote it to
        // an all-line incident or guess a cause from the number of minutes.
        if !active.contains(where: { $0.lineID == journey.line.id }),
           let status = state.lcdServiceStatus {
            result.insert(Row(line: LocalizedText(ja: journey.line.name, en: journey.line.nameEn),
                              section: LocalizedText(ja: "この電車", en: "This train"),
                              direction: nil, status: status, cause: nil), at: 0)
        }
        return result
    }

    let rows: [Row]
    let page: Int
    static let capacity = 2
    private enum Column: Int, CaseIterable {
        case line, section, direction, status, cause
    }
    private static let widths: [CGFloat] = [62, 78.5, 42, 73, 86.5]
    private static let titles = [
        LocalizedText(ja: "路線", en: "Line"), LocalizedText(ja: "区間", en: "Section"),
        LocalizedText(ja: "方向", en: "Direction"), LocalizedText(ja: "状況", en: "Status"),
        LocalizedText(ja: "原因", en: "Cause")
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: "運行情報").font(LCDFont.gothic(size: 12.6, weight: .bold))
                Text(verbatim: "/ Train Information").font(LCDFont.latin(size: 14))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 21)
            .background(LinearGradient(colors: [.white, Color(hex: "#E2E2E2")], startPoint: .top, endPoint: .bottom))
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Self.widths.indices, id: \.self) { i in
                        let title = Self.titles[i]
                        VStack(spacing: 0) {
                            LCDMapLabel(text: title.ja, font: LCDFont.gothic(size: 8, weight: .bold), color: .white)
                            LCDMapLabel(text: title.en, font: LCDFont.latin(size: 8), color: .white)
                        }
                        .padding(.top, 0.5)
                        .frame(width: Self.widths[i], height: 19.5)
                        .overlay(Rectangle().strokeBorder(Color.black.opacity(0.4), lineWidth: 0.35))
                    }
                }
                .background(LinearGradient(colors: [Color(hex: "#306DF6"), Color(hex: "#0000B9")],
                                           startPoint: .top, endPoint: .bottom))
                ForEach(0..<Self.capacity, id: \.self) { slot in
                    let index = page * Self.capacity + slot
                    let row = rows.indices.contains(index) ? rows[index] : nil
                    HStack(spacing: 0) {
                        ForEach(Column.allCases, id: \.self) { column in
                            Group {
                                if let row {
                                    cell(row.cells[column.rawValue], column: column)
                                } else {
                                    Color.white
                                }
                            }
                            .frame(width: Self.widths[column.rawValue], height: 39.75)
                            .overlay(Rectangle().strokeBorder(Color.black.opacity(0.2), lineWidth: 0.35))
                        }
                    }
                    .overlay(alignment: .top) { Color.black.opacity(0.55).frame(height: 1) }
                }
            }
            .overlay(alignment: .bottom) { Color.black.opacity(0.55).frame(height: 1) }
            Text(verbatim: "\(page + 1)／\((rows.count + Self.capacity - 1) / Self.capacity)")
                .font(LCDFont.latin(size: 9))
                .scaleEffect(x: 1, y: 0.95, anchor: .trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 11)
                .frame(height: 16)
                .offset(y: -0.75)
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white)
    }

    // Keep the two station names intact even when the midpoint falls
    // inside a hyphenated name. Put “to” on the shorter row.
    private static func sectionRows(_ text: String) -> [String] {
        guard text.count > 14 else { return [text] }
        let endpoints = text.components(separatedBy: " to ")
        guard endpoints.count == 2, !endpoints[0].isEmpty, !endpoints[1].isEmpty else {
            return text.lcdRows(after: 14)
        }
        let from = endpoints[0], to = endpoints[1]
        return from.count <= to.count ? [from + " to", to] : [from, "to " + to]
    }

    @ViewBuilder private func cell(_ value: LocalizedText?, column: Column) -> some View {
        if let value, !value.ja.isEmpty || !value.en.isEmpty {
            let line = column == .line
            let english = value.en.isEmpty ? [] : column == .section
                ? Self.sectionRows(value.en) : value.en.lcdRows(after: line ? 12 : 14)
            let bilingual = !value.ja.isEmpty && !english.isEmpty
            // G09 uses a short indent for wrapped line names. Let longer
            // sections and branch names use the full cell before scaling.
            let indent = line && english.count > 1 && english.allSatisfy { $0.count <= 9 }
            VStack(spacing: 0) {
                if !value.ja.isEmpty {
                    LCDMapLabel(text: value.ja, font: LCDFont.gothic(size: 8.4, weight: .heavy))
                        .frame(height: 17)
                        .offset(y: bilingual ? 0.5 : 0)
                }
                if !english.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(english.indices, id: \.self) { i in
                            LCDMapLabel(text: english[i], font: .custom("HelveticaNeue-Medium", fixedSize: 9.6),
                                        anchor: english.count > 1 ? .leading : .center)
                                .frame(height: 8.8)
                                .scaleEffect(x: (column == .status || column == .cause) && english.count == 1 ? 0.95 : 1, y: 1)
                        }
                    }
                    .padding(.leading, indent ? 7 : 0)
                    .padding(.trailing, indent ? 5 : 0)
                    .frame(height: bilingual ? 20 : nil)
                    .offset(y: bilingual && english.count == 1 ? -1.75 : 0)
                }
            }
            // The five characters of 上り／下り span almost the entire
            // direction column. Keep the section inset for short values only.
            .padding(.horizontal, column == .direction ? 0.75 : 2)
            .padding(.leading, column == .section && value.ja.count <= 3 && value.en.count <= 4 ? 6 : 0)
        } else {
            Text(verbatim: "—").font(LCDFont.latin(size: 8))
        }
    }
}
