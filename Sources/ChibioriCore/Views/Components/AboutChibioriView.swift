import SwiftUI
import AppKit

@MainActor
public struct AboutChibioriView: View {
    @Environment(\.dismiss) private var dismiss
    private let updateManager = UpdateManager.shared

    public init() {}

    public var body: some View {
        VStack(spacing: 16) {
            MascotAsset.welcome.swiftUIImage
                .resizable()
                .scaledToFit()
                .frame(width: 144, height: 144)
                .shadow(color: Color.black.opacity(0.35), radius: 16, x: 0, y: 8)

            VStack(spacing: 4) {
                Text("Chibiori (千織)")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                Text("Version \(updateManager.currentVersion)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Text("Native, offline-first anime tracker & airing calendar for macOS.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)

            Divider()
                .padding(.vertical, 2)

            HStack(spacing: 10) {
                Button {
                    if let url = URL(string: "https://github.com/Ghostkwebb/Chibiori") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "link")
                        Text("GitHub")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassPill(tint: .secondary, isSelected: false)
                }
                .buttonStyle(.plain)

                Button {
                    dismiss()
                    updateManager.checkForUpdates(manual: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                        Text("Check Updates")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassPill(tint: .purple, isSelected: false)
                }
                .buttonStyle(.plain)

                Spacer()

                Button("Close") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 380)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.95))
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.black.opacity(0.35))
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.25), Color.white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: Color.black.opacity(0.35), radius: 20, x: 0, y: 8)
    }
}
