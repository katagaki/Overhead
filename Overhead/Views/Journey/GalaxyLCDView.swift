import SwiftUI
import Backbone

/// A night express with a gold route line and scheduled arrival times.
struct GalaxyLCDView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private let gold = Color(hex: "#F3D58B")
    private let navy = Color(hex: "#101831")

    var body: some View {
        FictionalPanel(journey: journey, state: state, accent: gold, background: navy) { board in
            VStack(spacing: 0) {
                headline(board)
                route(board)
            }
            .background(LinearGradient(colors: [navy, Color(hex: "#253359")],
                                       startPoint: .top, endPoint: .bottom))
        }
    }

    private func headline(_ board: FictionalServiceBoard) -> some View {
        let station = board.calls.first
        return HStack(spacing: 9) {
            VStack(spacing: 2) {
                Image(systemName: "moon.stars.fill").font(.system(size: 14))
                Text(verbatim: board.caption.0).font(LCDFont.gothic(size: 13, weight: .bold))
                Text(verbatim: board.caption.1).font(LCDFont.latin(size: 10, weight: .bold))
            }
            .foregroundStyle(gold).frame(width: 60)
            Rectangle().fill(gold.opacity(0.6)).frame(width: 1, height: 48)
            VStack(spacing: 0) {
                LCDMapLabel(text: station?.name ?? "—", font: LCDFont.gothic(size: 33, weight: .bold),
                            color: .white, tracking: 3).frame(height: 44)
                LCDMapLabel(text: station?.nameEn ?? "", font: LCDFont.latin(size: 15, weight: .bold),
                            color: gold).frame(height: 18)
            }
            if let station, !station.stationCode.isEmpty {
                StationNumberBadge(code: station.stationCode, color: lineColor, size: .regular,
                                   stationName: station.name, styleOverride: journey.line.badgeStyleId,
                                   lineId: journey.line.id)
                    .background(.white, in: RoundedRectangle(cornerRadius: 5))
                    .frame(width: 60)
            }
        }
        .padding(.horizontal, 10).frame(height: 76)
    }

    private func route(_ board: FictionalServiceBoard) -> some View {
        let count = min(board.calls.count, 5)
        let left = orientation == .left
        let indices = left ? Array((0..<count).reversed()) : Array(0..<count)
        let width = min(108, 344 / CGFloat(max(count, 1)))
        return HStack(spacing: 0) {
            ForEach(indices, id: \.self) { index in
                let station = board.calls[index]
                VStack(spacing: 0) {
                    Group {
                        if let minutes = board.times[index] {
                            Text(verbatim: "\(minutes) 分 min")
                        } else {
                            Text(verbatim: index == 0 ? board.caption.0 : "")
                        }
                    }
                    .font(LCDFont.gothic(size: 9, weight: .bold)).foregroundStyle(gold)
                    .frame(height: 13)
                    ZStack {
                        HStack(spacing: 0) {
                            Rectangle().fill(index == indices.first && !(index == 0 && board.multileg) ? .clear : board.incomingColor(left ? index + 1 : index, fallback: gold))
                            Rectangle().fill(index == indices.last && !(index == 0 && board.multileg) ? .clear : board.incomingColor(left ? index : index + 1, fallback: gold))
                        }
                        .frame(height: 3)
                        if index == 0 {
                            LCDPositionArrow(left: left, moving: board.phase != .dwelling)
                                .fill(gold).frame(width: 16, height: 13)
                        } else {
                            Circle().fill(navy).strokeBorder(gold, lineWidth: 2).frame(width: 10, height: 10)
                        }
                    }
                    .frame(height: 16)
                    LCDMapLabel(text: station.name, font: LCDFont.gothic(size: 12, weight: .bold),
                                color: index == 0 ? gold : .white)
                        .frame(width: width - 5, height: 16)
                    VStack(spacing: 0) {
                        ForEach(Array(station.nameEn.lcdRows(after: 12).enumerated()), id: \.offset) { _, row in
                            LCDMapLabel(text: row, font: LCDFont.latin(size: 8.5), color: .white)
                                .frame(width: width - 5, height: 10)
                        }
                    }
                    .frame(height: 20, alignment: .top)
                }
                .frame(width: width)
            }
        }
        .frame(maxWidth: .infinity).frame(height: 68)
    }
}
