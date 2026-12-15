import AVFoundation
import AppKit
import KeyboardShortcuts
import Observation
import TakkuCore
import os

private let logger = Logger(subsystem: "app.takku.takku", category: "meeting")

/// Starting and stopping the Meeting: permissions, recording, Meeting note, global shortcut.
/// At the stop the Meeting goes to `MeetingProcessor`, which processes it.
@MainActor
@Observable
final class MeetingController {
    /// When the Meeting in progress started; `nil` when idle.
    private var startedAt: Date?
    let recorder = MeetingRecorder()
    let models = TranscriptionModels()
    private let transcriber: LocalTranscriber
    private let diarizer = SpeakerDiarizer()
    private let speechDetector = SpeechDetector()
    private let voiceRecognizer = VoiceRecognizer()
    let processor: MeetingProcessor
    private var currentTakkuID: UUID?
    private var now = Date()
    private var isRequestingPermission = false
    private var ticker: Task<Void, Never>?
    /// Stops the Meeting in progress once nobody has spoken for 15 minutes (`LongRecording`).
    private var silenceWatch: Task<Void, Never>?
    /// The hours of the last "still recording" reminder, 0 before the first.
    @ObservationIgnored private var remindedHours = 0
    /// Menus being tracked. While the menu is open the timer does not touch observed state,
    /// otherwise every tick rebuilds its items (open submenus blink, the highlighted item loses
    /// its colour): it changes the title of the timer item in place instead.
    @ObservationIgnored private var openMenus = 0
    @ObservationIgnored private weak var openMenu: NSMenu?
    private let callDetector = CallDetector()
    let updates = UpdateChecker()
    /// The Recording folder of the Meeting in progress, where its Marks and Screenshots are saved.
    private var currentDirectory: URL?
    /// Captures that Processing must await so a Screenshot taken just before Stop is not lost.
    @ObservationIgnored private var pendingScreenshots: [UUID: [Task<Void, Never>]] = [:]
    /// The Meeting note of the Meeting in progress, where Takku created it; `nil` if it was not created.
    private var currentNoteURL: URL?
    /// The calendar events the Meeting in progress can be for, the likeliest first: the menu
    /// offers them when the guess is wrong (back-to-back or overlapping calls).
    private(set) var calendarEvents: [CalendarEvent] = []
    /// The event the note is named after, `nil` for none.
    private(set) var calendarEvent: CalendarEvent?
    /// The Marks of the Meeting in progress, in seconds from its start.
    private(set) var marks: [TimeInterval] = []
    /// For a second after a Mark the menu bar shows a star instead of the red dot.
    private(set) var isShowingMark = false
    /// The Screenshots of the Meeting in progress.
    private(set) var screenshotCount = 0
    /// For a second after a Screenshot the menu bar shows a camera instead of the red dot.
    private(set) var isShowingScreenshot = false
    /// A Screenshot was not taken for lack of the Screen Recording permission.
    private(set) var screenshotNotAllowed = false
    /// Tracks that stopped writing audio during the current Meeting (cleared at start/stop).
    private(set) var trackWriteHealth = TrackWriteHealth()
    /// Error currently shown in the Error Details window.
    private(set) var selectedError: ActionableError?
    /// The transcription model while it is downloading or loading, as the menu shows it.
    private(set) var modelMenuTitle: String?
    /// The latest phase, also while a menu is open (the observed title waits for it to close).
    @ObservationIgnored private var modelPhase = ModelMenuPhase.notLoaded
    @ObservationIgnored private var latestModelMenuTitle: String?
    /// The transcription model is in memory, ready for the next Meeting (the welcome window shows it).
    private(set) var isModelReady = false
    private(set) var microphoneDenied = false
    var recordingError: String?
    private(set) var lastRecordingDirectory: URL?
    /// The audio file being imported, as the menu shows it; `nil` when none.
    private(set) var importingFileName: String?
    private(set) var importingFileIndex = 0
    private(set) var importingFileTotal = 0
    /// The Speaker naming window's draft, if it is open.
    var speakerNaming: SpeakerNamingDraft?
    /// Tracks of the Meeting in progress already notified as silent since the start.
    @ObservationIgnored private var silentTracksNotified: Set<Track> = []
    /// Template for the Meeting in progress or the next one; it can change until the stop.
    var templateName = AppSettings.defaultTemplate {
        didSet {
            if let currentTakkuID { processor.templateChanged(takkuID: currentTakkuID, to: templateName) }
        }
    }

    init() {
        transcriber = LocalTranscriber(models: models)
        AppSettings.registerDefaults()
        models.keepPreviousDefault()
        AppSettings.saveMeetingLanguagesIfNeeded()
        #if DEBUG
        let hasTestIsolation = !Self.isAutomatedTest || Self.hasAutomatedTestIsolation
        #else
        let hasTestIsolation = true
        #endif
        if hasTestIsolation {
            try? TakkuFolder.ensureDefaultTemplate()
        }
        processor = MeetingProcessor(transcriber: transcriber, diarizer: diarizer, speechDetector: speechDetector)
        templateName = AppSettings.defaultTemplate
        Notifications.shared.configure()
        KeyboardShortcuts.onKeyDown(for: .startStopMeeting) { [weak self] in self?.toggle() }
        KeyboardShortcuts.onKeyDown(for: .markMoment) { [weak self] in self?.mark() }
        KeyboardShortcuts.onKeyDown(for: .takeScreenshot) { [weak self] in self?.takeScreenshot() }
        Notifications.shared.onAction = { [weak self] action, meeting in
            guard let self else { return }
            // A button on an old notification does nothing when its action no longer makes sense.
            switch action {
            case .startMeeting: if !self.isInProgress { Task { await self.start() } }
            case .stopMeeting: if self.isInProgress { self.stop() }
            case .nameSpeakers: if let meeting { self.nameSpeakers(of: meeting) }
            case .regenerateSummary: if let meeting { self.regenerateSummary(of: meeting) }
            }
        }
        callDetector.start { [weak self] in
            self?.isInProgress ?? false
        } suggest: { suggestion in
            switch suggestion {
            case .start(let app):
                Notifications.shared.notify(
                    title: String(localized: "Looks like a call in \(app)"), body: String(localized: "Start recording?"),
                    note: nil, action: .startMeeting
                )
            case .stop:
                Notifications.shared.notify(
                    title: String(localized: "The call seems over"), body: String(localized: "Stop recording?"),
                    note: nil, action: .stopMeeting
                )
            }
        }
        if hasTestIsolation {
            processor.resumeAfterLaunch()
            startHandlingRequests()
            startDailyCleanUp()
        }
        updates.isBusy = { [weak self] in
            guard let self else { return false }
            return isInProgress || processor.pendingCount > 0 || importingFileName != nil || isHandlingRequests
        }
        updates.start()
        keepTimerLiveWithoutRebuildingMenus()
        Task { [transcriber] in
            await transcriber.setPhaseHandler { [weak self] phase in
                Task { @MainActor in self?.modelPhaseChanged(phase) }
            }
        }
        // Downloads started from Settings show in the menu too, only for the model in use.
        models.onProgress = { [weak self] model, percent in
            guard let self, model == .selected else { return }
            if let percent {
                modelPhaseChanged(.downloading(percent: percent))
            } else if case .downloading = modelPhase {
                // Downloaded from Settings: nothing loads it until the next Meeting.
                modelPhaseChanged(ModelMenuPhase.notLoaded)
            }
        }
    }

    var isInProgress: Bool { startedAt != nil }

    /// The error to show in the menu: the recording's or the last Processing's.
    var lastError: String? { recordingError ?? processor.lastError }

    /// Menu item with the timer of the Meeting in progress, `nil` if there is none.
    var recordingMenuTitle: String? { recordingMenuTitle(at: now) }

    private func recordingMenuTitle(at date: Date) -> String? {
        guard let startedAt else { return nil }
        return Self.recordingMenuTitle(elapsedLabel(max(0, date.timeIntervalSince(startedAt))))
    }

    private static func recordingMenuTitle(_ elapsed: String) -> String {
        String(localized: "Recording · \(elapsed)")
    }

    /// Live audio status per Track for the recording menu, updated without flickering.
    var liveTrackStatuses: [(track: Track, status: LiveTrackStatus)] {
        guard let startedAt else { return [] }
        let elapsed = max(0, now.timeIntervalSince(startedAt))
        let lastSound = recorder.lastSoundTimes()
        return Track.allCases.map { track in
            let status = LiveTrackStatus.evaluate(
                lastSound: lastSound[track] ?? nil,
                elapsed: elapsed,
                writeFailure: trackWriteHealth.failure(for: track)
            )
            return (track, status)
        }
    }

    /// Builds an actionable error report for a global or per-Meeting error message.
    func actionableError(for message: String, meeting: MeetingProcessor.RecentMeeting? = nil) -> ActionableError {
        if let meeting {
            let caps = processor.capabilities(for: meeting)
            var savedParts: [String] = []
            if caps.hasRecording { savedParts.append(String(localized: "The Recording audio is still on this Mac.")) }
            if caps.hasTranscript { savedParts.append(String(localized: "The Transcript is saved.")) }
            if caps.hasNote { savedParts.append(String(localized: "The Meeting note is in your notes folder.")) }
            let whatIsSaved = savedParts.isEmpty
                ? String(localized: "Check the Recordings folder and your notes folder to verify what was written.")
                : savedParts.joined(separator: " ")

            let canRetry = caps.canReprocess || caps.canRegenerate
            let remedy: String
            if caps.canRegenerate {
                remedy = String(localized: "Check your Summary Profile or connection, then choose Retry or Regenerate Summary.")
            } else if caps.canReprocess {
                remedy = String(localized: "Check the error details, then choose Retry or Reprocess Recording.")
            } else if caps.canShowRegenerate && !caps.hasUsableProfile {
                remedy = String(localized: "Choose a Summary Profile in the menu, then Regenerate Summary.")
            } else {
                remedy = String(localized: "Check Settings and your notes folder permissions.")
            }
            return ActionableError(
                title: meeting.title,
                fullMessage: message,
                whatIsSaved: whatIsSaved,
                remedy: remedy,
                meetingID: meeting.id,
                canRetry: canRetry
            )
        }
        return ActionableError(
            title: String(localized: "Takku Error"),
            fullMessage: message,
            whatIsSaved: String(localized: "Existing notes, Transcripts, and Recordings were not deleted."),
            remedy: String(localized: "Review the details below and try again."),
            meetingID: nil,
            canRetry: false
        )
    }

    func showErrorDetails(_ error: ActionableError) {
        selectedError = error
        NSApplication.shared.activate()
        openWindow?(ErrorDetailsView.windowID)
    }

    func retryFromError(_ meetingID: UUID) {
        guard let meeting = processor.recent.first(where: { $0.id == meetingID }) else { return }
        let caps = processor.capabilities(for: meeting)
        if caps.canRegenerate, let profile = MeetingProcessor.usableSummaryProfile(AppSettings.activeProviderProfile) {
            processor.retry(meetingID, templateName: templateName, profile: profile, mode: .summary)
        } else if caps.canReprocess {
            processor.retry(meetingID, templateName: templateName, profile: AppSettings.activeProviderProfile, mode: .recording(fromScratch: false))
        }
    }

    /// Menu lines for Tracks that failed to write audio during the current Meeting.
    var trackWriteWarnings: [String] {
        trackWriteHealth.orderedFailures.map { failure in
            switch failure.track {
            case .me:
                String(localized: "⚠️ Microphone stopped saving audio (\(failure.reason))")
            case .others:
                String(localized: "⚠️ System audio stopped saving (\(failure.reason))")
            }
        }
    }

    private func handleTrackWriteFailure(track: Track, error: Error) {
        guard isInProgress else { return }
        guard let failure = trackWriteHealth.recordFailure(track: track, reason: error.localizedDescription) else { return }
        logger.error("Track \(track.rawValue, privacy: .public) stopped writing: \(error.logCode, privacy: .public) \(error, privacy: .private)")
        let title: String = switch track {
        case .me: String(localized: "Microphone stopped saving audio")
        case .others: String(localized: "System audio stopped saving")
        }
        Notifications.shared.notify(
            title: title,
            body: "\(failure.reason) \(failure.remedy)",
            note: nil
        )
    }

    /// Menu lines for the Tracks of the Meeting in progress that have had no sound for 2 minutes or more.
    var silenceWarnings: [String] {
        guard let startedAt else { return [] }
        let elapsed = now.timeIntervalSince(startedAt)
        let lastSound = recorder.lastSoundTimes()
        return Track.allCases.compactMap { track in
            guard !trackWriteHealth.hasFailure(for: track),
                  let trackLastSound = lastSound[track],
                  let minutes = TrackSilence.silentMinutes(lastSound: trackLastSound, now: elapsed)
            else { return nil }
            return switch track {
            case .me: String(localized: "⚠️ No sound from the microphone for \(minutes) min")
            case .others: String(localized: "⚠️ No sound from the system audio for \(minutes) min")
            }
        }
    }

    /// Once per Track per Meeting: a Track with no sound since the start means the Meeting would be lost.
    private func notifySilentTracks() {
        guard let startedAt else { return }
        let elapsed = Date().timeIntervalSince(startedAt)
        for (track, lastSound) in recorder.lastSoundTimes()
        where !trackWriteHealth.hasFailure(for: track) && !silentTracksNotified.contains(track) && TrackSilence.neverHeard(lastSound: lastSound, now: elapsed) {
            silentTracksNotified.insert(track)
            logger.error("No sound from the \(track.rawValue, privacy: .public) Track since the start")
            switch track {
            case .me:
                Notifications.shared.notify(
                    title: String(localized: "No sound from the microphone"),
                    body: String(localized: "Takku has recorded nothing from your microphone for 2 minutes. Check System Settings → Privacy & Security → Microphone."),
                    note: nil
                )
            case .others:
                Notifications.shared.notify(
                    title: String(localized: "No sound from the system audio"),
                    body: String(localized: "Takku has recorded nothing from the call for 2 minutes. Check System Settings → Privacy & Security → Screen & System Audio Recording."),
                    note: nil
                )
            }
        }
    }

    /// The shortcut or the menu: marks the current moment of the Meeting in progress as important. Saved at
    /// once, so a crash does not lose it; it stars the Transcript paragraph it falls in.
    func mark() {
        guard let startedAt else {
            NotificationCenter.default.post(name: .markWithoutMeeting, object: nil)
            return
        }
        saveMark(at: Date().timeIntervalSince(startedAt))
        // No sound: the system audio capture would record it in the Others Track.
        flash(\.isShowingMark)
    }

    private func saveMark(at time: TimeInterval) {
        guard let currentDirectory else { return }
        marks.append(time)
        do {
            try Marks.save(marks, inFolder: currentDirectory)
        } catch {
            logger.error("Mark not saved: \(error.logCode, privacy: .public) \(error, privacy: .private)")
            recordingError = error.localizedDescription
        }
    }

    /// Shows `indicator` in the menu bar for a second, in place of the red dot.
    private func flash(_ indicator: ReferenceWritableKeyPath<MeetingController, Bool>) {
        self[keyPath: indicator] = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?[keyPath: indicator] = false
        }
    }

    /// The shortcut or the menu: a Screenshot of the Meeting in progress, saved at once in the Recording
    /// folder, and a Mark at the same moment, made even when the Screenshot is not.
    func takeScreenshot() {
        guard let takkuID = currentTakkuID, let startedAt, let currentDirectory else {
            if !isInProgress { NotificationCenter.default.post(name: .screenshotWithoutMeeting, object: nil) }
            return
        }
        let time = Date().timeIntervalSince(startedAt)
        // A Screenshot is also a Mark, whether the asynchronous capture succeeds or not. Saving it
        // now keeps it even if Stop or a new Meeting changes the in-memory state meanwhile.
        saveMark(at: time)
        guard ScreenshotTaker.isAllowed() else {
            screenshotNotAllowed = true
            flash(\.isShowingMark)
            return
        }
        let capture = Task {
            do {
                // Before the indicator changes: without a window the image is the whole display,
                // menu bar included.
                let jpeg = try await ScreenshotTaker.jpeg()
                let folder = currentDirectory.appending(path: Screenshot.folderName, directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let taken = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
                let name = VaultNaming.available(
                    Screenshot.baseName(startedAt: startedAt, time: time),
                    taken: Set(taken.map { $0.deletingPathExtension().lastPathComponent })
                )
                try jpeg.write(to: folder.appending(path: "\(name).\(Screenshot.fileExtension)"), options: .atomic)
                if self.currentTakkuID == takkuID {
                    screenshotCount += 1
                    screenshotNotAllowed = false
                    flash(\.isShowingScreenshot)
                }
            } catch {
                logger.error("Screenshot not taken: \(error.logCode, privacy: .public) \(error, privacy: .private)")
                if self.currentTakkuID == takkuID {
                    recordingError = String(localized: "Screenshot not taken: \(error.localizedDescription)")
                    flash(\.isShowingMark)
                }
            }
        }
        pendingScreenshots[takkuID, default: []].append(capture)
    }

    /// Whether the Meeting in progress has its note in the Vault, to open from the menu.
    var hasNote: Bool { currentNoteURL != nil }

    /// From the menu: the note of the Meeting in progress, found again if it was renamed after
    /// another calendar event.
    func openNote() {
        guard let currentTakkuID, let vault = Vault.configured else { return }
        do {
            guard let note = try vault.findMeetingNote(takkuID: currentTakkuID, expected: currentNoteURL) else {
                recordingError = String(localized: "Meeting note not found in the notes folder.")
                return
            }
            Vault.openInEditor(note)
        } catch {
            recordingError = error.localizedDescription
        }
    }

    /// The global shortcut: starts or stops the Meeting from any app.
    func toggle() {
        if isInProgress {
            stop()
        } else {
            Task { await start() }
        }
    }

    func start() async {
        // The menu stays clickable while the permission prompt is open.
        guard !isInProgress, !isRequestingPermission else { return }
        isRequestingPermission = true
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        isRequestingPermission = false

        microphoneDenied = !granted
        guard granted else { return }

        now = Date()
        let model = TranscriptionModel.selected
        let transcription = MeetingTranscription(
            transcriber: transcriber, diarizer: diarizer, speechDetector: speechDetector, model: model,
            languages: AppSettings.meetingLanguages
        )
        let started: MeetingRecorder.Started
        do {
            started = try recorder.start(
                at: now,
                onSegmentClosed: { segment, directory in
                    Task { await transcription.segmentClosed(segment, in: directory) }
                },
                onWriteFailure: { [weak self] track, error in
                    Task { @MainActor [weak self] in
                        self?.handleTrackWriteFailure(track: track, error: error)
                    }
                }
            )
        } catch {
            logger.error("Starting the recording failed: \(error.logCode, privacy: .public) \(error, privacy: .private)")
            recordingError = error.localizedDescription
            return
        }
        startedAt = now
        recordingError = nil
        trackWriteHealth.reset()
        silentTracksNotified = []
        remindedHours = 0
        currentTakkuID = started.meetingID
        currentDirectory = started.directory
        marks = []
        screenshotCount = 0
        screenshotNotAllowed = false
        currentNoteURL = createMeetingNote(takkuID: started.meetingID, startedAt: now)
        processor.meetingStarted(
            takkuID: started.meetingID,
            startedAt: now,
            templateName: templateName,
            summaryProfile: AppSettings.activeProviderProfile,
            noteURL: currentNoteURL,
            transcription: transcription
        )
        startTicker()
        watchForSilence(transcription, takkuID: started.meetingID)

        // On first use this downloads the model: better while the Meeting is in progress.
        Task { [transcriber] in
            do {
                try await transcriber.prepare(model)
            } catch {
                logger.error("Preparing the model failed: \(error.logCode, privacy: .public) \(error, privacy: .private)")
            }
        }
    }

    func stop() {
        guard isInProgress else {
            assertionFailure("Stop without a Meeting in progress")
            return
        }
        startedAt = nil
        trackWriteHealth.reset()
        ticker?.cancel()
        ticker = nil
        silenceWatch?.cancel()
        silenceWatch = nil

        do {
            let stopped = try recorder.stop(at: Date())
            lastRecordingDirectory = stopped.directory
            if !stopped.errors.isEmpty {
                recordingError = String(localized: "Incomplete recording: \(stopped.errors.joined(separator: "; "))")
                logger.error("\(self.recordingError!, privacy: .private)")
            }
        } catch {
            logger.error("Closing the recording failed: \(error.logCode, privacy: .public) \(error, privacy: .private)")
            recordingError = error.localizedDescription
        }
        let captures = currentTakkuID.flatMap { pendingScreenshots.removeValue(forKey: $0) } ?? []
        if let currentTakkuID {
            if captures.isEmpty {
                processor.meetingStopped(takkuID: currentTakkuID)
            } else {
                Task {
                    for capture in captures { await capture.value }
                    processor.meetingStopped(takkuID: currentTakkuID)
                }
            }
        }
        currentTakkuID = nil
        currentDirectory = nil
        currentNoteURL = nil
        calendarEvents = []
        calendarEvent = nil
        marks = []
        screenshotCount = 0
        templateName = AppSettings.defaultTemplate
    }

    /// Opens the naming window only when both the Meeting note and a Transcript with Speakers exist.
    /// Set by the menu bar icon, the one view always on screen: notifications open windows with it.
    var openWindow: ((String) -> Void)?

    /// *Name speakers…*, from a notification: the Meeting may be gone from *Recent meetings* by then.
    func nameSpeakers(of takkuID: UUID) {
        let meeting = processor.recent.first { $0.id == takkuID }
            ?? MeetingProcessor.RecentMeeting(id: takkuID, title: String(localized: "Meeting"), status: .completed, failureReason: nil)
        guard meeting.status.canRetry, prepareSpeakerNaming(for: meeting) else { return }
        NSApplication.shared.activate()
        openWindow?(SpeakerNamesView.windowID)
    }

    /// *Regenerate Summary*, as in the menu: from the Transcript, with the Template and the Profile
    /// chosen now, so a Profile fixed after the failure is the one used.
    func regenerateSummary(of takkuID: UUID) {
        guard processor.recent.first(where: { $0.id == takkuID })?.status.canRetry ?? true else { return }
        _ = processor.retry(takkuID, templateName: templateName, profile: AppSettings.activeProviderProfile, mode: .summary)
    }

    func prepareSpeakerNaming(for meeting: MeetingProcessor.RecentMeeting) -> Bool {
        guard let context = processor.speakerNamingContext(meeting.id) else { return false }
        speakerNaming?.stop()
        let draft = SpeakerNamingDraft(
            takkuID: meeting.id, meetingTitle: meeting.title, speakers: context.speakers,
            names: context.names, participants: context.participants,
            samples: context.samples, player: context.player
        )
        speakerNaming = draft
        if AppSettings.recognizeVoices, let recording = context.recording {
            recognizeVoices(in: draft, recording: recording)
        }
        return true
    }

    /// Hears each Speaker's samples while the window is open, then suggests the names of the
    /// voices already known. Without the voices the window works as before: it only says so.
    private func recognizeVoices(in draft: SpeakerNamingDraft, recording: Recording) {
        let directory = MeetingProcessor.directory(for: draft.takkuID)
        let recognizer = voiceRecognizer
        draft.isRecognizingVoices = true
        draft.recognition = Task {
            defer { draft.isRecognizingVoices = false }
            let started = ContinuousClock.now
            do {
                for speaker in draft.speakers {
                    let samples = draft.samples[speaker] ?? []
                    guard !samples.isEmpty else { continue }
                    let embedding = try await recognizer.embedding(of: samples, in: recording, directory: directory)
                    try Task.checkCancellation()
                    draft.voices[speaker] = embedding
                }
            } catch is CancellationError {
                return
            } catch {
                logger.error("Voices not recognised: \(error.logCode, privacy: .public) \(error, privacy: .private)")
                draft.error = String(localized: "Voices not recognised: \(error.localizedDescription)")
                return
            }
            logger.notice("Voices of \(draft.voices.count, privacy: .public) Speakers heard in \(secondsSince(started), privacy: .public)")
            draft.suggest(from: VoiceStorage.load())
        }
    }

    /// Remembers the voices of the Speakers just named, if voice recognition is on. Called once
    /// the names are saved, which a failure here leaves alone: it returns what to tell the user.
    func rememberVoices(of draft: SpeakerNamingDraft) -> String? {
        guard AppSettings.recognizeVoices, !draft.voices.isEmpty else { return nil }
        var library = VoiceStorage.load()
        library.remember(names: draft.names, embeddings: draft.voices, meeting: draft.takkuID)
        do {
            try VoiceStorage.save(library)
            return nil
        } catch {
            logger.error("Voices not remembered: \(error.logCode, privacy: .public) \(error, privacy: .private)")
            return String(localized: "Names saved, but voices not remembered: \(error.localizedDescription)")
        }
    }

    /// Confirms the only Retry that can replace edits made to the Transcript in the Vault. By
    /// default the transcription already saved is reused where still valid; the checkbox redoes it all.
    func confirmReprocessing(_ takkuID: UUID) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Reprocess Recording?")
        alert.informativeText = String(localized: "Takku will rebuild the Transcript from the audio, with the current Vocabulary and Speaker names, reusing the transcription already saved where it is still valid. If Processing succeeds, edits you made to the current Transcript will be replaced.")
        let fromScratch = NSButton(checkboxWithTitle: String(localized: "Transcribe again from scratch (slower: also tells the voices apart again)"), target: nil, action: nil)
        fromScratch.state = .off
        alert.accessoryView = fromScratch
        alert.addButton(withTitle: String(localized: "Reprocess Recording"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        NSApplication.shared.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        processor.retry(
            takkuID, templateName: templateName, profile: AppSettings.activeProviderProfile,
            mode: .recording(fromScratch: fromScratch.state == .on)
        )
    }

    /// Revokes the keep-audio exception for a Recording, warning first if it is already past retention.
    /// Never deletes the audio immediately.
    func confirmStopKeeping(_ takkuID: UUID) {
        if RecordingStorage.wouldExpireIfUnkept(takkuID, days: AppSettings.retentionDays) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Stop keeping this Recording?")
            alert.informativeText = String(localized: "This Recording is already past the retention period and will be deleted at the next automatic cleanup. Revoking now does not delete it immediately.")
            alert.addButton(withTitle: String(localized: "Stop keeping"))
            alert.addButton(withTitle: String(localized: "Cancel"))
            NSApplication.shared.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        processor.setKeepRecording(false, for: takkuID)
    }

    /// Creates the Meeting note in the Vault and, if chosen in Settings, opens it in the Editor. If
    /// that fails the Meeting goes on anyway: the note will be created at the end of Processing.
    private func createMeetingNote(takkuID: UUID, startedAt: Date) -> URL? {
        guard let vault = Vault.configured else { return nil }
        do {
            // Read after the recording has started: the calendar never delays it.
            let events = MeetingCalendar.eventsInProgress(at: startedAt)
            let url = try vault.createMeetingNote(takkuID: takkuID, startedAt: startedAt, event: events.first)
            // Only with a note: without one there is nothing to point at another event.
            calendarEvents = events
            calendarEvent = events.first
            if AppSettings.opensNotes, AppSettings.opensNoteAtStart {
                Vault.openNewFileInEditor(url)
            }
            return url
        } catch {
            logger.error("Meeting note not created: \(error, privacy: .private)")
            recordingError = String(localized: "\(error.localizedDescription) The note will be created at the end of Processing.")
            return nil
        }
    }

    /// From the menu: audio or video files recorded elsewhere (a voice memo, a lecture, a call
    /// recorded by another app), each made a Meeting and processed like a recorded one, with the Template and
    /// Summary Profile chosen now.
    func chooseAudioToImport() {
        // Takku has no Dock icon: without activating it the panel would stay behind the others.
        NSApplication.shared.activate()
        let panel = NSOpenPanel()
        // Video too (mp4, mov): only its audio is read.
        panel.allowedContentTypes = [.audiovisualContent]
        panel.allowsMultipleSelection = true
        panel.message = String(localized: "Choose the recording of a meeting, a lecture or a voice memo, audio or video.")
        panel.prompt = String(localized: "Import")
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { await importAudio(urls) }
    }

    @ObservationIgnored private var importQueue: ImportQueue?
    @ObservationIgnored private var requestDispatcher: AppRequestDispatcher?
    @ObservationIgnored private var requestWatch: DispatchSourceFileSystemObject?

    private var sharedImportQueue: ImportQueue {
        if let importQueue { return importQueue }
        let queue = ImportQueue(
            onProgress: { [weak self] progress in
                guard let self else { return }
                self.importingFileName = progress?.fileName
                self.importingFileIndex = progress?.index ?? 0
                self.importingFileTotal = progress?.total ?? 0
            },
            runner: { [weak self] job in
                guard let self else { return }
                try await self.importFile(
                    job.url,
                    meetingID: job.meetingID,
                    templateName: job.templateName,
                    profile: job.profile,
                    title: job.title,
                    folder: job.folder,
                    notes: job.notes,
                    languages: job.languages,
                    transcriptionModelID: job.transcriptionModelID
                )
            }
        )
        importQueue = queue
        return queue
    }

    func importAudio(_ urls: [URL]) async {
        await sharedImportQueue.enqueueBatch(
            urls: urls,
            templateName: templateName,
            profile: AppSettings.activeProviderProfile
        ) { [weak self] url, error in
            logger.error("Import failed for \(url.lastPathComponent, privacy: .private): \(error, privacy: .private)")
            self?.recordingError = String(localized: "Not imported (\(url.lastPathComponent)): \(error.localizedDescription)")
        }
    }

    /// One file made a Meeting and queued; `meetingID`, `title`, `folder`, `notes` and `languages`
    /// come from `takku import`.
    private func importFile(
        _ url: URL, meetingID: UUID = UUID(), templateName: String, profile: ProviderProfile?,
        title: String? = nil, folder: String? = nil, notes: String? = nil, languages: [String]? = nil,
        transcriptionModelID: String? = nil
    ) async throws {
        importingFileName = url.lastPathComponent
        // Without --folder, where the Template puts its notes (`folder:`), else Meetings/.
        let folder = folder ?? TakkuFolder.template(named: templateName).folder
        let imported = try await AudioFileImport.run(
            url, meetingID: meetingID, into: MeetingRecorder.recordingsDirectory, segmentDuration: MeetingRecorder.segmentDuration
        )
        let recording = imported.recording
        logger.notice("Imported \(recording.segments.count) Segments as Meeting \(recording.meetingID, privacy: .public)")
        lastRecordingDirectory = imported.directory
        processor.meetingImported(
            takkuID: recording.meetingID, startedAt: recording.startedAt, templateName: templateName,
            summaryProfile: profile, noteURL: createImportedNote(imported, title: title, folder: folder, notes: notes),
            warnings: imported.warnings, noteFolder: folder, noteTitle: title, notes: notes, languages: languages,
            transcriptionModelID: transcriptionModelID
        )
    }

    /// The Meeting note of an imported file, not opened: the notification at the end of Processing
    /// opens it. If it cannot be created here, Processing creates it at the end.
    private func createImportedNote(
        _ imported: AudioFileImport.Imported, title: String?, folder: String?, notes: String?
    ) -> URL? {
        guard let vault = Vault.configured else { return nil }
        let startedAt = imported.recording.startedAt
        // Only a date from the file's metadata says when it was recorded: the date of a copied or
        // downloaded file would name the note after an unrelated event.
        let event = imported.isRecordingDate ? MeetingCalendar.eventsInProgress(at: startedAt).first : nil
        do {
            return try vault.createMeetingNote(
                takkuID: imported.recording.meetingID, startedAt: startedAt, event: event, isImport: true,
                folder: folder, title: title, personalNotes: notes
            )
        } catch {
            logger.error("Meeting note of the imported file not created: \(error, privacy: .private)")
            return nil
        }
    }

    // MARK: - Requests from the terminal (ADR 0015)

    /// `takku import` and `takku regenerate` write their requests here.
    nonisolated static var requestFolder: AppRequestFolder {
        AppRequestFolder(url: MeetingRecorder.recordingsDirectory.deletingLastPathComponent()
            .appending(path: "Requests", directoryHint: .isDirectory))
    }

    private var isHandlingRequests: Bool {
        requestDispatcher?.isHandling ?? false
    }

    /// Reads the requests folder now and whenever a file is added to it.
    private func startHandlingRequests() {
        let folder = Self.requestFolder
        do {
            try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        } catch {
            logger.error("Requests folder not created: \(error.logCode, privacy: .public) \(error, privacy: .private)")
            return
        }
        folder.removeStaleAnswers()
        requestDispatcher = AppRequestDispatcher(
            folder: folder,
            onUnreadable: { id in
                logger.error("Unreadable request \(id?.uuidString ?? "without id", privacy: .public)")
            },
            onAnswerWriteError: { [weak self] id, error in
                logger.error("Request \(id, privacy: .public) not answered: \(error, privacy: .private)")
                self?.recordingError = String(localized: "Could not write terminal request answer: \(error.localizedDescription)")
            },
            handler: { [weak self] request in
                guard let self else { return "Takku is closing." }
                return await self.handle(request)
            }
        )
        let descriptor = open(folder.url.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else {
            logger.error("Requests folder not watched: \(String(cString: strerror(errno)), privacy: .public)")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.takeRequests() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        requestWatch = source
        takeRequests()
    }

    /// Takes every request at once, so the command knows it was read, then answers them in order.
    private func takeRequests() {
        guard let dispatcher = requestDispatcher else { return }
        Task { await dispatcher.drain() }
    }

    /// Does what the request asks, as the menu would; returns why not, or `nil` when it was queued.
    /// In English, like the rest of the command's output.
    private func handle(_ request: AppRequest) async -> String? {
        guard request.version == AppRequest.currentVersion else {
            return "This Takku is a different version from the takku command: quit Takku and open it again."
        }
        switch request.kind {
        case .importAudio:
            guard let path = request.file else { return "The request names no file." }
            let profile: ProviderProfile?
            switch request.profile {
            case nil: profile = AppSettings.activeProviderProfile
            case .transcript: profile = nil
            case .profile(let id):
                guard let found = AppSettings.summaryProfiles.first(where: { $0.id == id }) else {
                    return "That Summary Profile no longer exists."
                }
                profile = found
            }
            do {
                try await sharedImportQueue.enqueue(ImportQueue.Job(
                    url: URL(filePath: path),
                    meetingID: request.meetingID,
                    templateName: request.template ?? templateName,
                    profile: profile,
                    title: request.title,
                    folder: request.folder,
                    notes: request.notes,
                    languages: request.languages,
                    transcriptionModelID: request.transcriptionModel
                ))
                logger.notice("Imported from the terminal as Meeting \(request.meetingID, privacy: .public)")
                return nil
            } catch {
                logger.error("Import from the terminal failed: \(error, privacy: .private)")
                return "Not imported: \(error.localizedDescription)"
            }
        case .regenerate, .reprocess:
            guard let record = processor.processingRecord(request.meetingID) else {
                return "No meeting with this id in Takku's recordings."
            }
            guard record.status.canRetry else {
                return "The meeting is still being recorded or processed."
            }
            let profile: ProviderProfile?
            switch request.profile {
            case nil:
                // The Meeting's own Profile, as it is now in Settings.
                if let own = record.summaryProfile {
                    guard let current = AppSettings.summaryProfiles.first(where: { $0.id == own.id }) else {
                        return "The meeting's Summary Profile no longer exists: choose one with --profile."
                    }
                    profile = current
                } else {
                    profile = nil
                }
            case .transcript:
                if request.kind == .regenerate {
                    return "Choose a Summary Profile with --profile to regenerate a Summary."
                }
                profile = nil
            case .profile(let id):
                guard let found = AppSettings.summaryProfiles.first(where: { $0.id == id }) else {
                    return "That Summary Profile no longer exists."
                }
                profile = found
            }
            if request.kind == .regenerate && profile == nil {
                return "The meeting has no Summary Profile: choose one with --profile."
            }
            if request.kind == .reprocess {
                guard processor.hasRecording(request.meetingID) else {
                    return "Recording not found: regenerate the Summary from the current Transcript instead."
                }
                guard processor.retry(
                    request.meetingID, templateName: request.template ?? record.templateName, profile: profile,
                    mode: .recording(fromScratch: request.fromScratch ?? false), forcingTemplate: true,
                    languages: request.languages, transcriptionModelID: request.transcriptionModel
                ) else {
                    return "The Recording cannot be reprocessed now."
                }
                logger.notice("Reprocess asked from the terminal for Meeting \(request.meetingID, privacy: .public)")
                return nil
            }
            guard processor.retry(
                request.meetingID, templateName: request.template ?? record.templateName, profile: profile,
                mode: .summary, forcingTemplate: true
            ) else {
                return "The Summary cannot be regenerated now."
            }
            logger.notice("Regeneration asked from the terminal for Meeting \(request.meetingID, privacy: .public)")
            return nil
        }
    }

    /// From the menu: the Meeting in progress is for another calendar event, or for none. The note
    /// takes its name (see `Vault.renameForEvent`) and, a moment later, its participants; Obsidian
    /// is shown the renamed note if it was showing it.
    func chooseCalendarEvent(_ event: CalendarEvent?) {
        guard event != calendarEvent, let currentTakkuID, let startedAt, let vault = Vault.configured else { return }
        do {
            guard let noteURL = try vault.findMeetingNote(takkuID: currentTakkuID, expected: currentNoteURL) else { return }
            // Read before the rename: afterwards Obsidian may already show another note.
            let wasShownInObsidian = vault.isShownInObsidian(noteURL) ?? true
            let url = try vault.renameForEvent(noteURL, startedAt: startedAt, from: calendarEvent, to: event)
            calendarEvent = event
            currentNoteURL = url
            processor.noteMoved(takkuID: currentTakkuID, to: url)
            if url != noteURL, wasShownInObsidian, AppSettings.opensNotes {
                RenamedNoteFollower.follow(url, in: vault)
            }
            // Always after the same wait, renamed or not: two choices in a row write in their order.
            Task { [weak self] in
                try? await Task.sleep(for: Vault.settleAfterRename)
                do {
                    // Found again: another choice in the meantime may have renamed it once more.
                    guard let note = try vault.findMeetingNote(takkuID: currentTakkuID, expected: url) else { return }
                    try vault.update(note) { $0.replaceParticipants(with: event?.participants ?? []) }
                } catch {
                    logger.error("Writing the event's participants failed: \(error.logCode, privacy: .public) \(error, privacy: .private)")
                    self?.recordingError = error.localizedDescription
                }
            }
        } catch {
            logger.error("Switching the calendar event failed: \(error.logCode, privacy: .public) \(error, privacy: .private)")
            recordingError = error.localizedDescription
        }
    }

    /// Expired audio is deleted at launch and then once a day.
    private func startDailyCleanUp() {
        Task { [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(24 * 60 * 60))
                guard let self else { return }
                self.processor.cleanUpExpiredRecordings()
            }
        }
    }

    /// From the welcome window: downloads and prepares the model before the first Meeting, which
    /// would otherwise wait for it. The menu shows the progress as during a Meeting.
    func prepareTranscriptionModel() async throws {
        try await transcriber.prepare(.selected)
    }

    private func keepTimerLiveWithoutRebuildingMenus() {
        let center = NotificationCenter.default
        center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] note in
            // Delivered on the main queue, where the menu lives.
            nonisolated(unsafe) let menu = note.object as? NSMenu
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.openMenus == 0 {
                    self.openMenu = menu
                    // Notes deleted or renamed in the Vault since the last time.
                    self.processor.refreshRecent()
                    self.processor.refreshPhaseMinutes()
                }
                self.openMenus += 1
            }
        }
        center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.openMenus = max(0, self.openMenus - 1)
                if self.openMenus == 0 { self.openMenu = nil }
                self.now = Date()
                if self.modelMenuTitle != self.latestModelMenuTitle { self.modelMenuTitle = self.latestModelMenuTitle }
            }
        }
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                if self.openMenus == 0 {
                    self.now = Date()
                } else {
                    self.updateOpenMenuTimer()
                }
                self.notifySilentTracks()
                self.remindIfLong()
            }
        }
    }

    /// From the second hour, once an hour: a Meeting can be left recording after the call.
    private func remindIfLong() {
        guard let startedAt,
              let hours = LongRecording.reminderHours(elapsed: Date().timeIntervalSince(startedAt), reminded: remindedHours)
        else { return }
        remindedHours = hours
        logger.notice("Recording for \(hours, privacy: .public) hours: reminder")
        Notifications.shared.notify(
            title: String(localized: "Takku has been recording for \(hours) hours"),
            body: String(localized: "Is the meeting still going on? If not, stop it."),
            note: nil, action: .stopMeeting
        )
    }

    /// `LongRecording.stopAfterSilence`; in Debug builds `-stopAfterSilenceSeconds 60` tries it in a minute.
    private static var stopAfterSilence: TimeInterval {
        #if DEBUG
        let seconds = UserDefaults.standard.double(forKey: "stopAfterSilenceSeconds")
        if seconds > 0 { return seconds }
        #endif
        return LongRecording.stopAfterSilence
    }

    /// Every minute, from what is already transcribed: 15 minutes with nobody speaking on either
    /// Track stops the Meeting and processes it. Time asleep does not count: the Mac records nothing.
    private func watchForSilence(_ transcription: MeetingTranscription, takkuID: UUID) {
        silenceWatch?.cancel()
        silenceWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                let progress = await transcription.speechProgress
                guard let self, !Task.isCancelled, self.currentTakkuID == takkuID else { return }
                guard LongRecording.nobodySpeaks(
                    lastSpeech: progress.lastSpeech, transcribedUntil: progress.transcribedUntil, after: Self.stopAfterSilence
                ) else { continue }
                logger.notice("Nobody has spoken for \(Int(Self.stopAfterSilence / 60), privacy: .public) minutes: stopping the Meeting")
                let note = self.currentNoteURL
                self.stop()
                Notifications.shared.notify(
                    title: String(localized: "Meeting stopped"),
                    body: String(localized: "Nobody has spoken for 15 minutes, so Takku stopped recording and is writing the note."),
                    note: note
                )
                return
            }
        }
    }

    /// Like the timer, the model's progress changes the open menu's item in place: rebuilding the
    /// menu at every percent would make it blink. An item appearing or disappearing waits for the
    /// menu to close.
    private func modelPhaseChanged(_ phase: LocalTranscriber.ModelPhase) {
        switch phase {
        case .notLoaded: modelPhaseChanged(ModelMenuPhase.notLoaded)
        case .loading(_, let firstTime): modelPhaseChanged(.loading(firstTime: firstTime))
        case .ready: modelPhaseChanged(ModelMenuPhase.ready)
        }
    }

    private func modelPhaseChanged(_ phase: ModelMenuPhase) {
        // Progress reports can arrive after the download is over.
        if case .downloading = phase {
            switch modelPhase {
            case .loading, .ready: return
            case .notLoaded, .downloading: break
            }
        }
        modelPhase = phase
        // Only on a change: every write of observed state rebuilds an open menu.
        let isReady = if case .ready = phase { true } else { false }
        if isReady != isModelReady { isModelReady = isReady }
        let title = Self.modelMenuTitle(phase)
        // Whole percents only: the download reports progress many times a second.
        guard title != latestModelMenuTitle else { return }
        logger.info("Transcription model: \(title ?? "ready or not loaded", privacy: .public)")
        if openMenus == 0 {
            modelMenuTitle = title
        } else if let shown = latestModelMenuTitle, let title {
            openMenu?.items.first { $0.title == shown }?.title = title
        }
        latestModelMenuTitle = title
    }

    private static func modelMenuTitle(_ phase: ModelMenuPhase) -> String? {
        switch phase {
        case .notLoaded, .ready:
            nil
        case .downloading(let percent) where percent < 100:
            String(localized: "Downloading transcription model… \(percent)%")
        case .downloading, .loading(firstTime: true):
            String(localized: "Preparing transcription model, first time only: a few minutes…")
        case .loading(firstTime: false):
            String(localized: "Loading transcription model…")
        }
    }

    /// Another open menu (e.g. a picker in Settings) has no timer item: nothing changes.
    private func updateOpenMenuTimer() {
        guard let title = recordingMenuTitle(at: Date()) else { return }
        let prefix = Self.recordingMenuTitle("")
        openMenu?.items.first { $0.title.hasPrefix(prefix) }?.title = title
    }
}

/// What the menu says about the transcription model.
private enum ModelMenuPhase {
    case notLoaded
    case downloading(percent: Int)
    case loading(firstTime: Bool)
    case ready
}
