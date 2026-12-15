import AppKit
import SwiftUI
import TakkuCore

/// What Takku keeps on this Mac outside the Vault: the audio (how long, how much, where, kept
/// exceptions, expiring failures, and deleting audio ahead of time) and the Summary log.
struct RecordingsSection: View {
    @State private var days = AppSettings.retentionDays
    @State private var sizeState: RecordingStorageCoordinator.SizeState = .calculating
    @State private var isCleaning = false
    @State private var keptRecordings: [RecordingStorage.KeptRecording] = []
    @State private var expiringFailed: [RecordingStorage.ExpiringRecording] = []
    @State private var revokingKept: RecordingStorage.KeptRecording?
    @State private var cleanupProblems: [String] = []
    @State private var isConfirmingDeletion = false
    @State private var summaryLogPolicy = AppSettings.summaryLogPolicy
    @State private var summaryLogSize: Int64 = 0
    @State private var isConfirmingSummaryLogDeletion = false

    var body: some View {
        Section {
            Picker("Keep audio for", selection: $days) {
                ForEach(Self.dayChoices(including: days), id: \.self) { count in
                    if count == 1 { Text("1 day").tag(Int?.some(count)) } else { Text("\(count) days").tag(Int?.some(count)) }
                }
                Divider()
                Text("Forever").tag(Int?.none)
            }
            // Applied by the cleanup at launch and once a day: a choice made by mistake must not
            // delete audio on the spot.
            .onChange(of: days) {
                AppSettings.retentionDays = days
                reloadStorageState()
            }
            LabeledContent("Audio on this Mac") {
                HStack {
                    switch sizeState {
                    case .calculating:
                        ProgressView().controlSize(.small)
                        Text("Calculating…").foregroundStyle(.secondary)
                    case .loaded(let bytes):
                        Text(bytes.formatted(.byteCount(style: .file)))
                    case .partial(let bytes, let errors):
                        Text("\(bytes.formatted(.byteCount(style: .file))) (\(errors.count) unreadable)")
                            .foregroundStyle(.secondary)
                    case .failed(let message):
                        Text(message).foregroundStyle(.red)
                    }
                    MoreMenu {
                        Button("Show in Finder", action: showInFinder)
                        Divider()
                        Button(isCleaning ? "Deleting audio…" : "Delete audio…", role: .destructive) {
                            isConfirmingDeletion = true
                        }
                        .disabled(isCleaning || sizeState == .calculating || sizeState.bytes == 0)
                    }
                }
            }
            if !cleanupProblems.isEmpty {
                Text(cleanupProblems.joined(separator: "\n"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } footer: {
            Text("About 20 MB per hour of meeting. Notes and Transcripts stay in the notes folder: once the audio is deleted, you can still regenerate the Summary from the Transcript.")
                .foregroundStyle(.secondary)
        }

        if !keptRecordings.isEmpty {
            Section("Kept Recordings") {
                ForEach(keptRecordings) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                            if item.wouldExpireOnNextCleanup {
                                Text("Past retention: will expire at the next cleanup if revoked.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Excluded from automatic cleanup.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Stop keeping") {
                            if item.wouldExpireOnNextCleanup {
                                revokingKept = item
                            } else {
                                RecordingStorage.setKept(false, for: item.id)
                                reloadStorageState()
                            }
                        }
                    }
                }
            }
        }

        if !expiringFailed.isEmpty {
            Section("Failed Recordings Expiring Soon") {
                ForEach(expiringFailed) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                            let expiry = item.warning.expiresAt.formatted(date: .abbreviated, time: .shortened)
                            let detail: String = switch item.warning.failedPhase {
                            case .transcription:
                                String(localized: "Transcript missing · audio expires \(expiry)")
                            case .summary:
                                String(localized: "Summary failed (Transcript saved) · audio expires \(expiry)")
                            }
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Keep audio") {
                            RecordingStorage.setKept(true, for: item.id)
                            reloadStorageState()
                        }
                    }
                }
            }
        }

        Section {
            Toggle(
                "Keep a Summary log",
                isOn: Binding(
                    get: { summaryLogPolicy.permanentEnabled },
                    set: { enabled in
                        summaryLogPolicy.permanentEnabled = enabled
                        if enabled {
                            summaryLogPolicy.temporaryUntil = nil
                            summaryLogPolicy.previousChoice = nil
                        }
                        AppSettings.summaryLogPolicy = summaryLogPolicy
                    }
                )
            )
            if let until = summaryLogPolicy.temporaryUntil, summaryLogPolicy.isTemporarilyActive() {
                HStack {
                    Text("Temporarily on until \(until.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Stop now") {
                        summaryLogPolicy.cancelTemporary()
                        AppSettings.summaryLogPolicy = summaryLogPolicy
                    }
                }
            } else if !summaryLogPolicy.permanentEnabled {
                HStack {
                    Text("Need to debug a Template? Turn logging on temporarily.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Enable for 24 hours") {
                        summaryLogPolicy.enableTemporarily(for: 24 * 3600)
                        AppSettings.summaryLogPolicy = summaryLogPolicy
                    }
                }
            }
            LabeledContent("Summary log") {
                HStack {
                    Text(summaryLogSize.formatted(.byteCount(style: .file)))
                    MoreMenu {
                        Button("Show in Finder", action: showSummaryLogInFinder)
                        Divider()
                        Button("Delete log…", role: .destructive) { isConfirmingSummaryLogDeletion = true }
                            .disabled(summaryLogSize == 0)
                    }
                }
            }
        } header: {
            Text("Summary Log")
        } footer: {
            Text("Stores full Summary requests (Transcript, Template, Personal notes) and replies in ~/.takku/summary-log (up to 5 MB, oldest removed first). Independent of audio retention; turning it off keeps existing entries until you delete them.")
                .foregroundStyle(.secondary)
        }
        .onAppear { reloadStorageState() }
        .confirmationDialog(
            String(localized: "Delete the audio of concluded Meetings?"),
            isPresented: $isConfirmingDeletion
        ) {
            Button("Delete audio", role: .destructive) {
                guard !isCleaning else { return }
                isCleaning = true
                Task {
                    defer { isCleaning = false }
                    if let result = await RecordingStorage.deleteAudioAsync(olderThanDays: 0, respectKeepList: true) {
                        cleanupProblems = result.problems
                    }
                    await reloadStorageStateAsync()
                }
            }
        } message: {
            if keptRecordings.isEmpty {
                Text("It cannot be undone. Meetings being recorded or processed are not touched.")
            } else {
                Text("It cannot be undone. \(keptRecordings.count) kept Recording(s) and Meetings being recorded or processed are not touched.")
            }
        }
        .confirmationDialog(
            String(localized: "Stop keeping \"\(revokingKept?.title ?? "")\"?"),
            isPresented: Binding(
                get: { revokingKept != nil },
                set: { if !$0 { revokingKept = nil } }
            )
        ) {
            Button("Stop keeping", role: .destructive) {
                if let item = revokingKept {
                    RecordingStorage.setKept(false, for: item.id)
                    reloadStorageState()
                }
                revokingKept = nil
            }
        } message: {
            Text("This Recording is already past the retention period and will be deleted at the next automatic cleanup. Revoking now does not delete the audio immediately.")
        }
        .confirmationDialog(
            String(localized: "Delete the Summary log?"),
            isPresented: $isConfirmingSummaryLogDeletion
        ) {
            Button("Delete log", role: .destructive) {
                SummaryLogStorage.deleteAll()
                summaryLogSize = SummaryLogStorage.size()
            }
        } message: {
            Text("It cannot be undone. Notes and Transcripts in the notes folder are not touched.")
        }
    }

    private func reloadStorageState() {
        sizeState = .calculating
        Task { await reloadStorageStateAsync() }
    }

    private func reloadStorageStateAsync() async {
        sizeState = await RecordingStorage.audioSizeAsync()
        keptRecordings = RecordingStorage.keptRecordings(days: days)
        expiringFailed = RecordingStorage.expiringFailedRecordings(days: days).allAtRisk
        summaryLogPolicy = AppSettings.summaryLogPolicy
        summaryLogSize = SummaryLogStorage.size()
    }

    /// The usual choices, and the current one if it was set to another number before.
    private static func dayChoices(including current: Int?) -> [Int] {
        Set([1, 3, 7, 14, 30, 60, 90] + [current].compactMap { $0 }).sorted()
    }

    private func showInFinder() {
        let folder = MeetingRecorder.recordingsDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    private func showSummaryLogInFinder() {
        let folder = TakkuFolder.summaryLogFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}
