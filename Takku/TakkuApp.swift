import AppKit
import KeyboardShortcuts
import SwiftUI
import TakkuCore

@main
struct TakkuApp: App {
    @State private var controller: MeetingController

    init() {
        if CommandLine.arguments.contains(ScreenshotTaker.checkArgument) {
            exit(CGPreflightScreenCaptureAccess() ? 0 : 1)
        }
        TerminalCommand.runIfRequested()
        #if DEBUG
        WelcomeRender.runIfRequested()
        #endif
        _controller = State(initialValue: MeetingController())
        DockPresence.start()
    }

    var body: some Scene {
        MenuBarExtra {
            MeetingMenu(controller: controller)
        } label: {
            MenuBarLabel(controller: controller)
                #if DEBUG
                .task { await controller.runSmokeTestIfRequested() }
                #endif
        }

        Settings {
            SettingsView(models: controller.models, updates: controller.updates)
        }

        Window("Welcome to Takku", id: WelcomeView.windowID) {
            WelcomeView(controller: controller)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(WelcomeView.isNeededAtLaunch ? .presented : .suppressed)

        Window("Name speakers", id: SpeakerNamesView.windowID) {
            SpeakerNamesView(controller: controller)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)

        Window("Error Details", id: ErrorDetailsView.windowID) {
            ErrorDetailsView(controller: controller)
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
    }
}

private struct MenuBarLabel: View {
    let controller: MeetingController
    @Environment(\.openWindow) private var openWindow

    // While recording only the red dot: narrow, so it does not end up behind the notch.
    // The duration is in the menu.
    var body: some View {
        icon.onAppear { [openWindow] in controller.openWindow = { openWindow(id: $0) } }
    }

    @ViewBuilder private var icon: some View {
        if controller.isShowingScreenshot {
            Image(nsImage: .screenshotIndicator)
        } else if controller.isShowingMark {
            Image(nsImage: .markIndicator)
        } else if controller.isInProgress {
            Image(nsImage: .recordingIndicator)
        } else if controller.processor.pendingCount > 0 || controller.importingFileName != nil {
            Image(systemName: "hourglass")
        } else {
            Image("MenuBarIcon")
                .renderingMode(.template)
                .accessibilityLabel(Text(verbatim: "Takku"))
        }
    }
}

private struct MeetingMenu: View {
    let controller: MeetingController
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @AppStorage(AppSettings.activeProviderProfileKey) private var activeProfileID = ""
    @AppStorage(AppSettings.vaultPathKey) private var vaultPath = ""

    var body: some View {
        if controller.isInProgress {
            Text(verbatim: controller.recordingMenuTitle ?? "")
            ForEach(controller.liveTrackStatuses, id: \.track) { item in
                Label(item.status.label(for: item.track), systemImage: item.status.symbolName(for: item.track))
            }
            if let event = controller.calendarEvent {
                Label(event.title.isEmpty ? String(localized: "Untitled event") : event.title, systemImage: "calendar")
            }
            // The shortcuts are global: KeyboardShortcuts shows them as menu keys and runs them itself.
            Button("Stop meeting") { controller.stop() }
                .globalKeyboardShortcut(.startStopMeeting)
            Button("Mark this moment") { controller.mark() }
                .globalKeyboardShortcut(.markMoment)
            Button("Take a screenshot") {
                // Once the menu has closed, so it is not in the image.
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    controller.takeScreenshot()
                }
            }
            .globalKeyboardShortcut(.takeScreenshot)
            if controller.hasNote {
                Button("Open note") { controller.openNote() }
            }
            if !controller.marks.isEmpty {
                Text("Marked moments: \(controller.marks.count)")
            }
            if controller.screenshotCount > 0 {
                Text("Screenshots: \(controller.screenshotCount)")
            }
            if !controller.calendarEvents.isEmpty {
                CalendarEventMenu(controller: controller)
            }
        } else {
            Button("Start meeting") { Task { await controller.start() } }
                .globalKeyboardShortcut(.startStopMeeting)
            if controller.importingFileName == nil {
                Button("Import audio…") { controller.chooseAudioToImport() }
            }
        }
        if let importingFileName = controller.importingFileName {
            if controller.importingFileTotal > 1 {
                Text("Importing file \(controller.importingFileIndex)/\(controller.importingFileTotal): \(importingFileName)…")
            } else {
                Text("Importing \(importingFileName)…")
            }
        }

        // With "Transcript only" there is no Summary, so no Template to choose.
        if !activeProfileID.isEmpty {
            Picker("Template", selection: Bindable(controller).templateName) {
                ForEach(TakkuFolder.templateChoices(including: controller.templateName), id: \.self) { Text($0).tag($0) }
            }
        }
        // A Meeting's Profile is fixed at the start: changing it while recording would have no effect.
        if !controller.isInProgress {
            ProviderProfileMenu()
        }

        if let modelMenuTitle = controller.modelMenuTitle {
            Divider()
            Text(verbatim: modelMenuTitle)
        }
        if controller.processor.pendingCount > 0 {
            Divider()
            if let currentTitle = controller.processor.currentTitle {
                Text(currentTitle).lineLimit(1)
            }
            if let currentPhase = controller.processor.currentPhase {
                Text(currentPhase.label(minutes: controller.processor.phaseMinutes))
                if currentPhase != .stopping {
                    Button("Stop processing") { controller.processor.stopCurrent() }
                }
            } else if controller.processor.currentTitle == nil {
                Text("Processing…")
            }
            if controller.processor.pendingCount > 1 {
                Text("\(controller.processor.pendingCount - 1) more queued")
            }
        }

        if let lastError = controller.lastError {
            Divider()
            ErrorMenuButton(
                controller: controller,
                error: controller.actionableError(for: lastError)
            )
        }

        if !controller.processor.expiringFailed.isEmpty {
            Divider()
            Menu("Recordings expiring soon (\(controller.processor.expiringFailed.count))") {
                ForEach(controller.processor.expiringFailed) { item in
                    Menu(item.title) {
                        let expiry = item.warning.expiresAt.formatted(date: .abbreviated, time: .shortened)
                        switch item.warning.failedPhase {
                        case .transcription:
                            Text("Transcript missing · expires \(expiry)")
                        case .summary:
                            Text("Summary failed (Transcript saved) · expires \(expiry)")
                        }
                        if item.warning.canReprocess {
                            Button("Reprocess Recording…") { controller.confirmReprocessing(item.id) }
                        }
                        if item.warning.canRegenerate {
                            if let activeProfile = MeetingProcessor.usableSummaryProfile(AppSettings.activeProviderProfile) {
                                Button("Regenerate Summary") {
                                    controller.processor.retry(
                                        item.id, templateName: controller.templateName,
                                        profile: activeProfile, mode: .summary
                                    )
                                }
                            } else {
                                Button("Regenerate Summary — choose a Summary Profile") {}
                                    .disabled(true)
                            }
                        }
                        Button("Keep audio") { controller.processor.setKeepRecording(true, for: item.id) }
                    }
                }
            }
        }

        if !controller.processor.recent.isEmpty {
            Divider()
            // The last Meeting's frequent actions on the first level; rarer actions live in More actions.
            if let latest = controller.processor.recent.first, latest.status.canRetry {
                Section {
                    MeetingActions(controller: controller, meeting: latest, compactForTopLevel: true)
                } header: {
                    RecentMeetingsMenu.headerLabel(latest)
                }
            }
            RecentMeetingsMenu(controller: controller)
        }

        #if DEBUG
        if let directory = controller.lastRecordingDirectory, !controller.isInProgress {
            Button("Show last Recording in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([directory])
            }
        }
        if controller.processor.lastTranscriptURL != nil {
            Button("Open last Transcript") { controller.processor.openLastTranscript() }
        }
        #endif

        if controller.microphoneDenied {
            Divider()
            Button("Microphone not authorized: open System Settings…") {
                PrivacyPane.microphone.open()
            }
        }
        if controller.screenshotNotAllowed {
            Divider()
            Button("Screenshot not taken: allow Screen Recording in System Settings…") {
                PrivacyPane.screenRecording.open()
            }
        }

        if let release = controller.updates.available {
            Divider()
            Button("Takku \(release.version) is available…") { controller.updates.check() }
        }

        Divider()
        if vaultPath.isEmpty {
            Button("Set up Takku…") {
                NSApplication.shared.activate()
                openWindow(id: WelcomeView.windowID)
            }
        }
        Button("Settings…") {
            // Takku has no Dock icon: without activating it the window would stay behind the others.
            NSApplication.shared.activate()
            openSettings()
        }
        .keyboardShortcut(",")

        if !controller.isInProgress {
            Button("Quit Takku") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

/// Clickable menu item for an error that opens the full keyboard-accessible Error Details window.
private struct ErrorMenuButton: View {
    let controller: MeetingController
    let error: ActionableError

    var body: some View {
        Button {
            controller.showErrorDetails(error)
        } label: {
            Label("\(error.menuSummary) — Details…", systemImage: "exclamationmark.triangle")
        }
    }
}

/// The calendar event the Meeting in progress is for: Takku's guess, or another event in progress
/// at the start (the next call, one at the same time), or none.
private struct CalendarEventMenu: View {
    let controller: MeetingController

    var body: some View {
        Picker("Calendar event", selection: Binding(
            get: { controller.calendarEvent },
            set: { controller.chooseCalendarEvent($0) }
        )) {
            ForEach(controller.calendarEvents, id: \.self) { event in
                Text(verbatim: label(event)).tag(Optional(event))
            }
            Text("None").tag(CalendarEvent?.none)
        }
    }

    /// "Weekly sync · 12:00–12:30": the time tells back-to-back events apart.
    private func label(_ event: CalendarEvent) -> String {
        let title = event.title.isEmpty ? String(localized: "Untitled event") : event.title
        let start = event.start.formatted(date: .omitted, time: .shortened)
        let end = event.end.formatted(date: .omitted, time: .shortened)
        return "\(title) · \(start)–\(end)"
    }
}

/// The last five Meetings: open their files, name Speakers and choose how to process them again.
private struct RecentMeetingsMenu: View {
    let controller: MeetingController
    /// The *Show all* item names the Editor chosen in Settings.
    @AppStorage(AppSettings.editorKey) private var editor = ""

    var body: some View {
        Menu("Recent meetings") {
            ForEach(controller.processor.recent) { meeting in
                Menu {
                    MeetingActions(controller: controller, meeting: meeting, compactForTopLevel: false)
                } label: {
                    Self.headerLabel(meeting)
                }
            }
            if let vault = Vault.configured {
                Divider()
                let showAll = Vault.ShowAll(Editor.resolved(chosen: editor))
                Button(showAll.title) { vault.show(showAll) }
            }
        }
    }

    @ViewBuilder
    static func headerLabel(_ meeting: MeetingProcessor.RecentMeeting) -> some View {
        switch meeting.status {
        case .recording:
            Label(meeting.title, systemImage: "record.circle.fill")
        case .queued, .processing, .regenerating:
            Label(meeting.title, systemImage: "hourglass")
        case .completed:
            Text(verbatim: meeting.title)
        case .failed:
            Label(meeting.title, systemImage: "exclamationmark.triangle")
        }
    }
}

/// What can be done with one Meeting: only actions possible in its current state are offered.
private struct MeetingActions: View {
    let controller: MeetingController
    let meeting: MeetingProcessor.RecentMeeting
    let compactForTopLevel: Bool
    @Environment(\.openWindow) private var openWindow
    @AppStorage(AppSettings.activeProviderProfileKey) private var activeProfileID = ""
    @AppStorage(AppSettings.summaryProfilesKey) private var profilesData: Data?

    private var activeProfile: ProviderProfile? {
        _ = activeProfileID
        _ = profilesData
        return MeetingProcessor.usableSummaryProfile(AppSettings.activeProviderProfile)
    }

    var body: some View {
        let caps = controller.processor.capabilities(for: meeting)

        if let failureReason = meeting.failureReason {
            ErrorMenuButton(
                controller: controller,
                error: controller.actionableError(for: failureReason, meeting: meeting)
            )
        }
        if caps.canOpenNote {
            Button("Open note") { controller.processor.openNote(meeting.id) }
        }
        if caps.canOpenTranscript {
            Button("Open Transcript") { controller.processor.openTranscript(meeting.id) }
        }
        if caps.canNameSpeakers {
            Button("Name speakers…") {
                if controller.prepareSpeakerNaming(for: meeting) {
                    NSApplication.shared.activate()
                    openWindow(id: SpeakerNamesView.windowID)
                }
            }
        }
        if caps.canShowRegenerate {
            if let activeProfile {
                Button("Regenerate Summary") {
                    controller.processor.retry(
                        meeting.id, templateName: controller.templateName,
                        profile: activeProfile, mode: .summary
                    )
                }
            } else {
                Button("Regenerate Summary — choose a Summary Profile") {}
                    .disabled(true)
                    .help(String(localized: "Choose a Summary Profile in the menu (not Transcript only) to regenerate a Summary."))
            }
        }
        if caps.canReprocess || caps.canKeepAudio {
            if compactForTopLevel {
                Menu("More actions") {
                    secondaryActions(caps: caps)
                }
            } else {
                secondaryActions(caps: caps)
            }
        }
        if caps.canStopProcessing {
            Button("Stop processing") { controller.processor.stop(meeting.id) }
        }
    }

    @ViewBuilder
    private func secondaryActions(caps: MeetingCapabilities) -> some View {
        if caps.canReprocess {
            Button("Reprocess Recording…") { controller.confirmReprocessing(meeting.id) }
        }
        if caps.canKeepAudio {
            if RecordingStorage.isKept(meeting.id) {
                Button("Stop keeping audio") { controller.confirmStopKeeping(meeting.id) }
            } else {
                Button("Keep audio") { controller.processor.setKeepRecording(true, for: meeting.id) }
            }
        }
    }
}

private extension NSImage {
    /// Red dot: menu bar images are monochrome unless `isTemplate` is turned off.
    static let recordingIndicator = indicator("record.circle.fill", String(localized: "Meeting in progress"))
    /// Shown for a second after a Mark, in the same red as the recording dot.
    static let markIndicator = indicator("star.circle.fill", String(localized: "Moment marked"))
    /// Shown for a second after a Screenshot, like the star after a Mark.
    static let screenshotIndicator = indicator("camera.circle.fill", String(localized: "Screenshot taken"))

    private static func indicator(_ symbol: String, _ description: String) -> NSImage {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)!
            .withSymbolConfiguration(.init(paletteColors: [.white, .systemRed]))!
        image.isTemplate = false
        return image
    }
}

/// Quick switch of the Summary Profile (e.g. from a test one to an EU one).
private struct ProviderProfileMenu: View {
    @AppStorage(AppSettings.activeProviderProfileKey) private var activeID = ""
    /// Observed, not read once: Profiles added, renamed or deleted in Settings show up at once.
    @AppStorage(AppSettings.summaryProfilesKey) private var profilesData: Data?

    var body: some View {
        Picker("Summary Profile", selection: $activeID) {
            Text("Transcript only").tag("")
            ForEach(AppSettings.decodeProfiles(profilesData)) { Text($0.displayName).tag($0.id.uuidString) }
        }
    }
}
