import SwiftUI
import SwiftData
import AppKit

@MainActor
public struct SidebarView: View {
    @Environment(NavigationState.self) private var navState
    @Environment(LibraryStore.self) private var libraryStore
    @Binding var selection: SidebarSelection?
    let onOpenAbout: () -> Void

    public init(selection: Binding<SidebarSelection?>, onOpenAbout: @escaping () -> Void = {}) {
        self._selection = selection
        self.onOpenAbout = onOpenAbout
    }

    public var body: some View {
        let counts = libraryStore.statusCounts

        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    sidebarNavList(counts: counts)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 16)
                    SidebarMascotButton(
                        maxWidth: 196,
                        isVisible: !navState.isCenterShowingMascot,
                        action: onOpenAbout
                    )
                }

                VStack(alignment: .leading, spacing: 0) {
                    sidebarNavList(counts: counts)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 10)
                    SidebarMascotButton(
                        maxWidth: 164,
                        isVisible: !navState.isCenterShowingMascot,
                        action: onOpenAbout
                    )
                }

                ScrollView(.vertical, showsIndicators: false) {
                    sidebarNavList(counts: counts)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .zIndex(1)

            // Footer: Version & Check for Updates
            Divider()
                .padding(.horizontal, 10)
                .zIndex(0)

            HStack(spacing: 8) {
                Text("v\(UpdateManager.shared.currentVersion)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    UpdateManager.shared.checkForUpdates(manual: true)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Check Updates")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .glassPill(tint: .secondary, isSelected: false)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .zIndex(0)
        }
        .background(.ultraThinMaterial)
    }

    private func sidebarNavList(counts: [WatchStatus: Int]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Section 1: MY LIBRARY
            sectionHeader("MY LIBRARY")

            SidebarItemButton(
                title: "All Anime",
                systemImage: "square.grid.2x2.fill",
                accentColor: .blue,
                badgeCount: libraryStore.allAnime.isEmpty ? nil : libraryStore.allAnime.count,
                isSelected: selection == .allAnime
            ) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                    selection = .allAnime
                }
            }

            ForEach(WatchStatus.allCases) { status in
                let cnt = counts[status, default: 0]
                SidebarItemButton(
                    title: status.displayName,
                    systemImage: status.systemImage,
                    accentColor: status.accentColor,
                    badgeCount: cnt > 0 ? cnt : nil,
                    isSelected: selection == .watchStatus(status)
                ) {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                        selection = .watchStatus(status)
                    }
                }
            }

            // Section 2: EXPLORE
            sectionHeader("EXPLORE")
                .padding(.top, 10)

            SidebarItemButton(
                title: "Search",
                systemImage: "magnifyingglass",
                accentColor: .teal,
                badgeCount: nil,
                isSelected: selection == .search
            ) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                    selection = .search
                }
            }

            SidebarItemButton(
                title: "Weekly Calendar",
                systemImage: "calendar.badge.clock",
                accentColor: .indigo,
                badgeCount: nil,
                isSelected: selection == .weeklyCalendar
            ) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                    selection = .weeklyCalendar
                }
            }

            let sequelCount = SequelAlertService.shared.alerts.count
            SidebarItemButton(
                title: "Sequel Alerts",
                systemImage: "bell.badge.fill",
                accentColor: .purple,
                badgeCount: sequelCount > 0 ? sequelCount : nil,
                isSelected: selection == .sequelAlerts
            ) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                    selection = .sequelAlerts
                }
            }

            // Section 3: DATA
            sectionHeader("DATA")
                .padding(.top, 10)

            SidebarItemButton(
                title: "Import / Export Data",
                systemImage: "arrow.triangle.2.circlepath.circle.fill",
                accentColor: .orange,
                badgeCount: nil,
                isSelected: selection == .backup
            ) {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                    selection = .backup
                }
            }
        }
        .padding(10)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(Color.secondary.opacity(0.85))
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }
}

private struct SidebarMascotButton: View {
    let maxWidth: CGFloat
    let isVisible: Bool
    let action: () -> Void

    @State private var isHovered = false
    @State private var cursorPushed = false

    var body: some View {
        Button(action: action) {
            MascotAsset.sidebar.swiftUIImage
                .resizable()
                .scaledToFit()
                .frame(maxWidth: maxWidth)
                .shadow(color: Color.black.opacity(0.28), radius: 10, x: 0, y: 2)
                .scaleEffect(isHovered ? 1.03 : 1.0, anchor: .bottom)
                .offset(y: 6)
                .padding(.top, 4)
                .padding(.bottom, 0)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.bottom, 0)
        .zIndex(1)
        .opacity(isVisible ? (isHovered ? 1.0 : 0.95) : 0.0)
        .allowsHitTesting(isVisible)
        .animation(.easeInOut(duration: 0.2), value: isVisible)
        .help("About Chibiori")
        .onHover { hovering in
            guard isVisible else {
                resetCursor()
                isHovered = false
                return
            }
            withAnimation(.spring(response: 0.22, dampingFraction: 0.72)) {
                isHovered = hovering
            }
            if hovering && !cursorPushed {
                NSCursor.pointingHand.push()
                cursorPushed = true
            } else if !hovering {
                resetCursor()
            }
        }
        .onChange(of: isVisible) { _, visible in
            if !visible {
                isHovered = false
                resetCursor()
            }
        }
        .onDisappear {
            resetCursor()
        }
    }

    private func resetCursor() {
        if cursorPushed {
            NSCursor.pop()
            cursorPushed = false
        }
    }
}

private struct SidebarItemButton: View {
    let title: String
    let systemImage: String
    let accentColor: Color
    let badgeCount: Int?
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                // Active indicator line
                if isSelected {
                    Capsule()
                        .fill(accentColor)
                        .frame(width: 3, height: 16)
                        .shadow(color: accentColor.opacity(0.6), radius: 4, x: 0, y: 0)
                } else {
                    Spacer().frame(width: 3)
                }

                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: isSelected ? .bold : .semibold))
                    .foregroundStyle(isSelected ? accentColor : (isHovered ? accentColor.opacity(0.9) : accentColor.opacity(0.75)))
                    .frame(width: 20)

                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.white : (isHovered ? Color.primary : Color.primary.opacity(0.85)))

                Spacer()

                if let count = badgeCount {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(isSelected ? Color.white : Color.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule()
                                .fill(isSelected ? Color.white.opacity(0.22) : Color.white.opacity(0.07))
                        )
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                ZStack {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        accentColor.opacity(0.24),
                                        accentColor.opacity(0.08)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(accentColor.opacity(0.35), lineWidth: 1)
                            )
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    }
                }
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.spring(response: 0.2, dampingFraction: 0.8)) {
                isHovered = hovering
            }
        }
    }
}
