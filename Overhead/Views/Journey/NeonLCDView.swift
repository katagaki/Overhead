import SwiftUI
import Backbone

/// A compact metro display with a high-contrast station card and a vertical stopping pattern.
struct NeonLCDView: View {
    let journey: Journey
    let state: TrainPositionState
    let lineColor: Color
    let orientation: TrainLCDOrientation

    private let mint = Color(hex: "#55E7CF")
    private let ink = Color(hex: "#071A29")
    private let pink = Color(hex: "#FF6192")

    var body: some View {
        FictionalPanel(journey: journey, state: state, accent: mint, background: ink) { board in
            HStack(spacing: 0) {
                if orientation == .left { route(board) }
                stationCard(board)
                if orientation == .right { route(board) }
            }
        }
    }

    private func stationCard(_ board: FictionalServiceBoard) -> some View {
        let station = board.calls.first
        return VStack(spacing: 2) {
            HStack(spacing: 6) {
                if let station, !station.stationCode.isEmpty {
                    StationNumberBadge(code: station.stationCode, color: lineColor, size: .regular,
                                       stationName: station.name, styleOverride: journey.line.badgeStyleId,
                                       lineId: journey.line.id)
                        .background(.white, in: RoundedRectangle(cornerRadius: 5))
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: board.caption.0).font(LCDFont.gothic(size: 13, weight: .bold))
                    Text(verbatim: board.caption.1).font(LCDFont.latin(size: 10, weight: .bold))
                }
                .foregroundStyle(mint)
                Spacer(minLength: 0)
                if let minutes = board.times.first ?? nil, minutes > 0 {
                    Text(verbatim: "\(minutes) 分 min").font(LCDFont.gothic(size: 10, weight: .bold))
                }
            }
            .frame(height: 32)
            LCDMapLabel(text: station?.name ?? "—", font: LCDFont.gothic(size: 39, weight: .bold),
                        color: .white, tracking: station?.name.count == 2 ? 5 : 0)
                .frame(height: 53)
            LCDMapLabel(text: station?.nameEn ?? "", font: LCDFont.latin(size: 18, weight: .bold), color: mint)
                .frame(height: 23)
        }
        .padding(.horizontal, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func route(_ board: FictionalServiceBoard) -> some View {
        let calls = Array(board.calls.prefix(5))
        if calls.count > 1 {
            VStack(spacing: 0) {
                ForEach(calls.indices, id: \.self) { index in
                    let station = calls[index]
                    HStack(spacing: 5) {
                        ZStack {
                            VStack(spacing: 0) {
                                Rectangle().fill(index == 0 && !board.multileg ? .clear : board.incomingColor(index, fallback: mint))
                                Rectangle().fill(index == calls.count - 1 ? .clear : board.incomingColor(index + 1, fallback: mint))
                            }
                            .frame(width: 3, height: 28)
                            if index == 0 {
                                LCDPositionArrow(left: false, moving: board.phase != .dwelling)
                                    .fill(pink).frame(width: 13, height: 15).rotationEffect(.degrees(90))
                            } else {
                                Circle().fill(ink).strokeBorder(mint, lineWidth: 2).frame(width: 9, height: 9)
                            }
                        }
                        .frame(width: 16)
                        VStack(spacing: 0) {
                            LCDMapLabel(text: station.name, font: LCDFont.gothic(size: 11, weight: .bold),
                                        color: index == 0 ? mint : .white, anchor: .leading).frame(height: 14)
                            LCDMapLabel(text: station.nameEn, font: LCDFont.latin(size: 8),
                                        color: .white, anchor: .leading).frame(height: 10)
                        }
                        if let minutes = board.times[index], index > 0 {
                            Text(verbatim: "\(minutes)分")
                                .font(LCDFont.gothic(size: 9, weight: .bold))
                                .lineLimit(1).minimumScaleFactor(0.5).frame(width: 27)
                        }
                    }
                    .padding(.horizontal, 6).frame(height: 28)
                    .background(index == 0 ? mint.opacity(0.13) : .clear)
                }
            }
            .frame(width: 150, height: 144)
            .background(.white.opacity(0.055))
        }
    }
}
