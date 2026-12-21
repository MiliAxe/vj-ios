import SwiftUI

struct RetroOSDOverlay: View {
    let style: RetroOverlayStyle
    let isRecording: Bool
    let elapsedSeconds: Int
    let profileName: String
    let audioLevel: Float

    private var accent: Color { GlassPalette.color(for: style) }

    private var timecode: String {
        let mins = elapsedSeconds / 60
        let secs = elapsedSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    var body: some View {
        VStack {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(isRecording ? GlassPalette.recRed : accent.opacity(0.6))
                        .frame(width: 10, height: 10)
                    Text(isRecording ? "REC" : "STBY")
                }
                Spacer()
                Text(timecode)
            }
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(profileName.uppercased())
                    Text(Date.now.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2.monospaced())
                }
                Spacer()
                HStack(spacing: 2) {
                    ForEach(0..<8, id: \.self) { idx in
                        let active = Float(idx) / 8.0 < audioLevel
                        RoundedRectangle(cornerRadius: 1)
                            .fill(active ? accent : accent.opacity(0.22))
                            .frame(width: 4, height: CGFloat(6 + idx * 2))
                    }
                }
            }
        }
        .font(.system(.caption, design: .monospaced).weight(.bold))
        .foregroundStyle(accent)
        .shadow(color: .black.opacity(0.85), radius: 2, x: 1, y: 1)
        .padding(20)
        .allowsHitTesting(false)
    }
}
