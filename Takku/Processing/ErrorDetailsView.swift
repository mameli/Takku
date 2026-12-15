import AppKit
import SwiftUI
import TakkuCore

/// Keyboard-accessible detail window for actionable errors opened from the menu bar,
/// replacing tooltip-only truncated error text.
struct ErrorDetailsView: View {
    static let windowID = "error-details"

    let controller: MeetingController
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        if let error = controller.selectedError {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    Text(error.title)
                        .font(.headline)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("What happened")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(error.fullMessage)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("What is saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(error.whatIsSaved)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("What you can do")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(error.remedy)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                DisclosureGroup("Technical details") {
                    Text(error.technicalDetails)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                }

                HStack {
                    Button(copied ? "Copied" : "Copy details") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(error.copyableReport, forType: .string)
                        copied = true
                    }
                    Spacer()
                    if error.canRetry, let meetingID = error.meetingID {
                        Button("Retry") {
                            controller.retryFromError(meetingID)
                            dismiss()
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(20)
            .frame(width: 440)
            .onChange(of: error.id) { copied = false }
        } else {
            ContentUnavailableView("No error selected", systemImage: "checkmark.circle")
                .frame(width: 340, height: 180)
        }
    }
}
