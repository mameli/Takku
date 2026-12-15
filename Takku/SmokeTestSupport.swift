#if DEBUG
import Foundation
import TakkuCore

/// Isolated smoke-test harness compiled only in Debug builds.
/// Refuses to run unless `-vaultPath`, `-testSummaryBaseURL`, `-dataDirectory`, and
/// `-testTakkuFolder` are all set to a sandboxed location outside real user data.
extension MeetingController {
    static var isAutomatedTest: Bool {
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        return ["smokeTestSeconds", "transcribeRecording", "regenerateMeeting", "importAudio"]
            .contains { arguments[$0] != nil }
    }

    static var hasAutomatedTestIsolation: Bool {
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        guard ["vaultPath", "testSummaryBaseURL", "dataDirectory", "testTakkuFolder"]
            .allSatisfy({ arguments[$0] != nil }),
            let dataPath = arguments["dataDirectory"] as? String,
            let takkuPath = arguments["testTakkuFolder"] as? String
        else { return false }
        let normalized: (String) -> [String] = {
            URL(filePath: $0, directoryHint: .isDirectory).resolvingSymlinksInPath().standardizedFileURL.pathComponents
        }
        let sandbox = normalized(URL(filePath: dataPath, directoryHint: .isDirectory)
            .deletingLastPathComponent().path(percentEncoded: false))
        let takkuFolder = normalized(takkuPath)
        return takkuFolder.starts(with: sandbox)
            && takkuFolder != sandbox
            && takkuFolder != normalized(URL.homeDirectory.appending(path: ".takku").path(percentEncoded: false))
    }

    func runSmokeTestIfRequested() async {
        guard !Self.isAutomatedTest || Self.hasAutomatedTestIsolation else {
            recordingError = "Automated test refused: -vaultPath, -testSummaryBaseURL, -dataDirectory and -testTakkuFolder are required."
            writeSmokeTestOutcome(nil)
            return
        }
        if let id = UserDefaults.standard.string(forKey: "regenerateMeeting").flatMap(UUID.init(uuidString:)) {
            processor.retry(
                id, templateName: UserDefaults.standard.string(forKey: "regenerateTemplate") ?? templateName,
                profile: AppSettings.activeProviderProfile
            )
            await processor.waitUntilIdle()
            writeSmokeTestOutcome(processor.lastNoteURL)
            return
        }
        if let path = UserDefaults.standard.string(forKey: "transcribeRecording") {
            let url = await processor.reprocess(URL(filePath: path, directoryHint: .isDirectory))
            writeSmokeTestOutcome(url)
            return
        }
        if let path = UserDefaults.standard.string(forKey: "importAudio") {
            await importAudio([URL(filePath: path)])
            await processor.waitUntilIdle()
            writeSmokeTestOutcome(processor.lastNoteURL ?? processor.lastTranscriptURL)
            return
        }

        let seconds = UserDefaults.standard.integer(forKey: "smokeTestSeconds")
        guard seconds > 0 else { return }
        await start()
        if isInProgress {
            let changeAfter = UserDefaults.standard.integer(forKey: "simulateMicrophoneChangeAfter")
            if changeAfter > 0, changeAfter < seconds {
                try? await Task.sleep(for: .seconds(changeAfter))
                recorder.simulateMicrophoneChange()
                try? await Task.sleep(for: .seconds(seconds - changeAfter))
            } else {
                try? await Task.sleep(for: .seconds(seconds))
            }
            if isInProgress { stop() }
        }
        writeSmokeTestOutcome(lastRecordingDirectory)
    }

    private func writeSmokeTestOutcome(_ url: URL?) {
        let outcome = lastError.map { "error: \($0)" } ?? "ok: \(url?.path ?? "-")"
        try? outcome.write(
            to: MeetingRecorder.recordingsDirectory.deletingLastPathComponent().appending(path: "smoke-test.txt"),
            atomically: true, encoding: .utf8
        )
    }
}
#endif
