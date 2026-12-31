import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import AppKit

public enum MALImportFilterOption: String, CaseIterable, Identifiable {
    case completedOnly = "Completed Only"
    case watchingOnly = "Watching Only"
    case planToWatchOnly = "Plan to Watch Only"
    case allStatuses = "All Statuses"

    public var id: String { rawValue }

    public var allowedSet: Set<WatchStatus>? {
        switch self {
        case .completedOnly:
            return [.completed]
        case .watchingOnly:
            return [.watching]
        case .planToWatchOnly:
            return [.planToWatch]
        case .allStatuses:
            return nil
        }
    }
}

@MainActor
public struct BackupManagementView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(LibraryStore.self) private var libraryStore

    @State private var exportMessage: String? = nil
    @State private var exportIsError = false
    @State private var importMessage: String? = nil
    @State private var importIsError = false
    @State private var malImportMessage: String? = nil
    @State private var malImportIsError = false
    @State private var selectedMALFilter: MALImportFilterOption = .completedOnly
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var isMALImporting = false
    @State private var showClearCacheAlert = false
    @State private var clearCacheMessage: String? = nil

    public init() {}

    private var totalEpisodesWatched: Int {
        libraryStore.totalEpisodesWatched
    }

    public var body: some View {
        ZStack {
            AmbientGlowBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Overview stats
                    LibraryStatsCard(
                        totalCount: libraryStore.allAnime.count,
                        watchingCount: libraryStore.statusCounts[.watching, default: 0],
                        completedCount: libraryStore.statusCounts[.completed, default: 0],
                        totalEpisodesWatched: totalEpisodesWatched
                    )
                    .padding(18)
                    .glassCard(cornerRadius: 18)

                    // Apple iCloud & CloudKit Synchronization Card
                    ICloudSyncCard(
                        onSyncNow: {
                            CloudSyncService.shared.performAutoCloudBackup(from: libraryStore.allAnime, force: true)
                        },
                        onRevealInFinder: {
                            CloudSyncService.shared.revealInFinder()
                        }
                    )
                    .padding(18)
                    .glassCard(cornerRadius: 18)

                    // MyAnimeList (MAL) XML Import Section
                    malImportSection
                        .padding(18)
                        .glassCard(cornerRadius: 18)

                    // JSON Backup Export Section
                    exportSection
                        .padding(18)
                        .glassCard(cornerRadius: 18)

                    // JSON Backup Import Section
                    importSection
                        .padding(18)
                        .glassCard(cornerRadius: 18)

                    // Maintenance & Cache Section
                    maintenanceSection
                        .padding(18)
                        .glassCard(cornerRadius: 18)

                    // Software Update Section
                    updateSection
                        .padding(18)
                        .glassCard(cornerRadius: 18)
                }
                .padding(20)
            }
        }
        .navigationTitle("Import / Export JSON & MAL")
        .alert("Clear Cover Cache", isPresented: $showClearCacheAlert) {
            Button("Clear Cache", role: .destructive) {
                Task {
                    await CoverImageManager.shared.clearCache()
                    clearCacheMessage = "Covers cache cleared successfully."
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will remove all downloaded poster images from Application Support/Chibiori/Covers. They will be re-downloaded on demand.")
        }
    }

    // MARK: - MyAnimeList XML Import Section
    private var malImportSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "doc.badge.arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.purple)
                Text("MYANIMELIST (MAL) XML IMPORT")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.primary)
            }

            Text("Export your list from MyAnimeList (Export panel at myanimelist.net/panel.php?go=export) and upload the XML file here. You can choose to import only your Completed anime or all list statuses.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineSpacing(2)

            // Status Filter Selection
            VStack(alignment: .leading, spacing: 6) {
                Text("Import Filter:")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    ForEach(MALImportFilterOption.allCases) { option in
                        let isSelected = selectedMALFilter == option
                        Button {
                            withAnimation(.spring(response: 0.25)) {
                                selectedMALFilter = option
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                Text(option.rawValue)
                                    .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .glassPill(tint: isSelected ? .purple : .secondary, isSelected: isSelected)
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            let missingCoversCount = libraryStore.missingCoversCount

            HStack(spacing: 12) {
                Button {
                    importMALXMLFile()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.doc.fill")
                        Text("Select & Import MAL XML File...")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .disabled(isMALImporting || MetadataHydrationService.shared.isHydrating)

                if missingCoversCount > 0 {
                    Button {
                        Task {
                            await MetadataHydrationService.shared.hydrateMissingMetadata(context: modelContext)
                            libraryStore.reload(notifyCloudSync: true)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "photo.badge.arrow.down")
                            Text("Fetch Missing Posters (\(missingCoversCount))")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .disabled(MetadataHydrationService.shared.isHydrating)
                }

                Button {
                    Task {
                        await MetadataHydrationService.shared.syncActiveAiringStatuses(context: modelContext, forceAll: true)
                        libraryStore.reload(notifyCloudSync: true)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text("Sync Airing Statuses & Episodes")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .disabled(MetadataHydrationService.shared.isHydrating)
            }

            if MetadataHydrationService.shared.isHydrating {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: MetadataHydrationService.shared.currentProgress)
                        .progressViewStyle(.linear)
                    Text(MetadataHydrationService.shared.statusMessage ?? "Fetching poster artwork...")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.purple)
                }
                .padding(.top, 4)
            } else if let malImportMessage {
                if malImportIsError {
                    MascotInlineErrorBanner(
                        title: "MAL XML Import Failed",
                        message: malImportMessage,
                        imageSize: 84,
                        retryTitle: "Retry"
                    ) {
                        importMALXMLFile()
                    }
                    .padding(.top, 4)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(malImportMessage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Export Section
    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("EXPORT CHIBIORI BACKUP")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)

            Text("Export your entire local library as a standardized JSON backup file. All queue ordering, custom ratings, personal notes, and timestamps are preserved.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            Button {
                exportBackupFile()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.up")
                    Text("Export Library to JSON...")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
            .buttonStyle(.bordered)
            .disabled(isExporting)

            if let exportMessage {
                if exportIsError {
                    MascotInlineErrorBanner(
                        title: "Backup Export Failed",
                        message: exportMessage,
                        imageSize: 84,
                        retryTitle: "Retry"
                    ) {
                        exportBackupFile()
                    }
                } else {
                    Text(exportMessage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.green)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Import Section
    private var importSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("IMPORT CHIBIORI JSON BACKUP")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)

            Text("Import records from a previous Chibiori JSON backup file.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            Button {
                importBackupFile()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.arrow.down")
                    Text("Import Backup JSON...")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
            .buttonStyle(.bordered)
            .disabled(isImporting)

            if let importMessage {
                if importIsError {
                    MascotInlineErrorBanner(
                        title: "Backup Import Failed",
                        message: importMessage,
                        imageSize: 84,
                        retryTitle: "Retry"
                    ) {
                        importBackupFile()
                    }
                } else {
                    Text(importMessage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.blue)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Maintenance Section
    private var maintenanceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("STORAGE & MAINTENANCE")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)

            Text("Poster images are stored locally in Application Support/Chibiori/Covers for instant offline access.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            Button(role: .destructive) {
                showClearCacheAlert = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                    Text("Clear Poster Image Cache")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
            }
            .buttonStyle(.bordered)

            if let clearCacheMessage {
                Text(clearCacheMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Helper File Panel Handlers
    private func importMALXMLFile() {
        isMALImporting = true
        malImportMessage = nil
        malImportIsError = false

        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [UTType.xml, UTType(filenameExtension: "xml") ?? .xml]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false
        openPanel.canChooseFiles = true

        openPanel.begin { response in
            if response == .OK, let url = openPanel.url {
                do {
                    let data = try Data(contentsOf: url)
                    let summary = try BackupService.shared.importMALXML(
                        data: data,
                        allowedStatuses: selectedMALFilter.allowedSet,
                        context: modelContext
                    )
                    libraryStore.reload(notifyCloudSync: true)
                    malImportMessage = "Successfully imported \(summary.insertedCount) new anime and updated \(summary.updatedCount) entries from your MyAnimeList XML! (Filter: \(selectedMALFilter.rawValue))"

                    // Automatically fetch missing cover images & metadata in background
                    Task {
                        await MetadataHydrationService.shared.hydrateMissingMetadata(context: modelContext)
                        libraryStore.reload(notifyCloudSync: true)
                    }
                } catch {
                    malImportIsError = true
                    malImportMessage = "Failed to parse MAL XML: \(error.localizedDescription)"
                }
            }
            isMALImporting = false
        }
    }

    private func exportBackupFile() {
        isExporting = true
        exportMessage = nil
        exportIsError = false

        do {
            let animeCount = libraryStore.allAnime.count
            let data = try BackupService.shared.generateExportData(from: libraryStore.allAnime)

            let savePanel = NSSavePanel()
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyy-MM-dd"
            let dateStr = dateFormatter.string(from: Date())
            savePanel.allowedContentTypes = [UTType.json]
            savePanel.nameFieldStringValue = "Chibiori_Backup_\(dateStr).json"
            savePanel.canCreateDirectories = true

            savePanel.begin { response in
                if response == .OK, let url = savePanel.url {
                    do {
                        try data.write(to: url, options: .atomic)
                        exportMessage = "Successfully exported \(animeCount) anime records to \(url.lastPathComponent)."
                    } catch {
                        exportIsError = true
                        exportMessage = "Export failed: \(error.localizedDescription)"
                    }
                }
                isExporting = false
            }
        } catch {
            exportIsError = true
            exportMessage = "Failed to encode backup data: \(error.localizedDescription)"
            isExporting = false
        }
    }

    private func importBackupFile() {
        isImporting = true
        importMessage = nil
        importIsError = false

        let openPanel = NSOpenPanel()
        openPanel.allowedContentTypes = [UTType.json]
        openPanel.allowsMultipleSelection = false
        openPanel.canChooseDirectories = false
        openPanel.canChooseFiles = true

        openPanel.begin { response in
            if response == .OK, let url = openPanel.url {
                do {
                    let data = try Data(contentsOf: url)
                    let summary = try BackupService.shared.importBackup(data: data, context: modelContext)
                    libraryStore.reload(notifyCloudSync: true)
                    importMessage = "Import completed! Parsed: \(summary.totalParsed), Added: \(summary.insertedCount), Updated: \(summary.updatedCount)."
                } catch {
                    importIsError = true
                    importMessage = "Failed to import JSON: \(error.localizedDescription)"
                }
            }
            isImporting = false
        }
    }

    // MARK: - Software Update Section
    private var updateSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.cyan)
                Text("SOFTWARE UPDATES & RELEASES")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.primary)

                Spacer()

                Text("v\(UpdateManager.shared.currentVersion)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(.cyan)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.cyan.opacity(0.15))
                    .clipShape(Capsule())
            }

            Text("Chibiori checks GitHub Releases for new updates automatically. You can install new releases and relaunch with 1 click without rebuilding manually.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineSpacing(2)

            HStack(spacing: 12) {
                Button {
                    UpdateManager.shared.checkForUpdates(manual: true)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text("Check for Updates...")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .glassPill(tint: .cyan, isSelected: false)
                }
                .buttonStyle(.plain)

                Button {
                    if let url = URL(string: "https://github.com/Ghostkwebb/Chibiori/releases") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "globe")
                        Text("View on GitHub")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassPill(tint: .secondary, isSelected: false)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
