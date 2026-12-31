import SwiftUI

public enum MascotStateStyle: Sendable {
    case hero
    case compact
}

public struct MascotStateView: View {
    @Environment(NavigationState.self) private var navState: NavigationState?

    let asset: MascotAsset
    let title: String
    let message: String?
    let style: MascotStateStyle
    let imageSize: CGFloat?
    let useCard: Bool
    let actionTitle: String?
    let actionIcon: String?
    let action: (() -> Void)?

    public init(
        asset: MascotAsset,
        title: String,
        message: String? = nil,
        style: MascotStateStyle = .hero,
        imageSize: CGFloat? = nil,
        useCard: Bool? = nil,
        actionTitle: String? = nil,
        actionIcon: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.asset = asset
        self.title = title
        self.message = message
        self.style = style
        self.imageSize = imageSize
        self.useCard = useCard ?? false
        self.actionTitle = actionTitle
        self.actionIcon = actionIcon
        self.action = action
    }

    public var body: some View {
        Group {
            switch style {
            case .hero:
                heroBody
            case .compact:
                compactBody
            }
        }
    }

    private var heroBody: some View {
        let resolvedSize = imageSize ?? 210
        let content = ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 26) {
                asset.swiftUIImage
                    .resizable()
                    .scaledToFit()
                    .frame(width: resolvedSize, height: resolvedSize)
                    .shadow(color: Color.black.opacity(0.32), radius: 18, x: 0, y: 8)

                VStack(alignment: .leading, spacing: 10) {
                    Text(title)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let message, !message.isEmpty {
                        Text(message)
                            .font(.system(size: 13.5))
                            .foregroundStyle(.secondary)
                            .lineSpacing(2.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let actionTitle, let action {
                        actionButton(title: actionTitle, icon: actionIcon, action: action)
                            .padding(.top, 6)
                    }
                }
                .frame(width: 280, alignment: .leading)
            }

            VStack(spacing: 14) {
                let narrowSize = min(resolvedSize, 168)
                asset.swiftUIImage
                    .resizable()
                    .scaledToFit()
                    .frame(width: narrowSize, height: narrowSize)
                    .shadow(color: Color.black.opacity(0.32), radius: 16, x: 0, y: 6)

                Text(title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)

                if let message, !message.isEmpty {
                    Text(message)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }

                if let actionTitle, let action {
                    actionButton(title: actionTitle, icon: actionIcon, action: action)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: 340)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(maxWidth: 580)

        return Group {
            if useCard {
                content.glassCard(cornerRadius: 20)
            } else {
                content
            }
        }
        .onAppear {
            navState?.registerHeroMascot()
        }
        .onDisappear {
            navState?.unregisterHeroMascot()
        }
    }

    private var compactBody: some View {
        let resolvedSize = imageSize ?? 128
        let content = VStack(spacing: 10) {
            asset.swiftUIImage
                .resizable()
                .scaledToFit()
                .frame(width: resolvedSize, height: resolvedSize)
                .shadow(color: Color.black.opacity(0.30), radius: 14, x: 0, y: 6)

            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)

            if let message, !message.isEmpty {
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
            }

            if let actionTitle, let action {
                actionButton(title: actionTitle, icon: actionIcon, action: action)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)

        return Group {
            if useCard {
                content.glassCard(cornerRadius: 18)
            } else {
                content
            }
        }
    }

    private func actionButton(title: String, icon: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                }
                Text(title)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
    }
}

public struct MascotInlineErrorBanner: View {
    let title: String
    let message: String
    let imageSize: CGFloat
    let retryTitle: String?
    let onRetry: (() -> Void)?

    public init(
        title: String,
        message: String,
        imageSize: CGFloat = 84,
        retryTitle: String? = "Retry",
        onRetry: (() -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.imageSize = imageSize
        self.retryTitle = retryTitle
        self.onRetry = onRetry
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 14) {
            MascotAsset.error.swiftUIImage
                .resizable()
                .scaledToFit()
                .frame(width: imageSize, height: imageSize)
                .shadow(color: Color.black.opacity(0.28), radius: 10, x: 0, y: 4)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.orange)

                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if let retryTitle, let onRetry {
                Button(retryTitle, action: onRetry)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 14)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }
}
