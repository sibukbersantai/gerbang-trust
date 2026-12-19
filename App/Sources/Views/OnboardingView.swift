import GerbangTrustCore
import SwiftUI
import VisionKit

/// Set up this phone without a PC: scan the setup QR, open the setup link, or type the code.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @State private var scanning = false
    @FocusState private var codeFocused: Bool

    private var scannerAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if case .pendingApproval(let org, let since) = model.enrollment {
                        PendingApprovalCard(organisation: org, since: since)
                    } else {
                        header
                        if case .denied = model.enrollment {
                            Label("Your IT team declined this device. Ask them why, then try again with a new code.",
                                  systemImage: "xmark.octagon")
                                .font(.subheadline).foregroundStyle(.red)
                        }
                        steps
                        if let error = model.enrollmentError { ErrorCard(error: error) }
                        actions
                        PostureCard(posture: model.posture, hardwareKey: model.usingHardwareKey)
                            .padding()
                            .background(.background.secondary, in: .rect(cornerRadius: 16))
                    }
                }
                .padding(20)
            }
            .navigationTitle("Set up this iPhone")
            .sheet(isPresented: $scanning) {
                QRScannerView { payload in
                    scanning = false
                    model.submitEnrollment(payload)
                }
                .ignoresSafeArea()
            }
            .onOpenURL { model.submitEnrollment($0.absoluteString) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "lock.shield").font(.system(size: 44)).foregroundStyle(.tint)
            Text("Work apps, kept safe on your phone")
                .font(.title2.bold())
            Text("Setup takes about a minute and needs only this phone.")
                .foregroundStyle(.secondary)
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 12) {
            StepRow(number: 1, text: "Scan the setup QR or type the code from your IT team's welcome email.")
            StepRow(number: 2, text: "We check this phone's security. Nothing personal leaves the device.")
            StepRow(number: 3, text: "Your IT team's policy approves the phone, usually right away.")
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            if scannerAvailable {
                Button {
                    model.clearEnrollmentError()
                    scanning = true
                } label: {
                    Label("Scan setup QR", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            HStack {
                TextField("Setup code, e.g. K7QD-2M9X", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    .focused($codeFocused)
                    .submitLabel(.go)
                    .onSubmit { submitCode() }
                Button("Continue") { submitCode() }
                    .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
            .background(.background.secondary, in: .rect(cornerRadius: 12))

            if !scannerAvailable {
                Text("No camera? Typing the code works the same way.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func submitCode() {
        codeFocused = false
        model.submitEnrollment(code)
    }
}

private struct StepRow: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.subheadline.bold())
                .frame(width: 26, height: 26)
                .background(.tint.opacity(0.15), in: .circle)
            Text(text).font(.subheadline)
        }
    }
}

private struct ErrorCard: View {
    let error: EnrollmentError

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(OnboardingText.title(error), systemImage: "exclamationmark.triangle.fill")
                .font(.headline).foregroundStyle(.orange)
            Text(OnboardingText.remedy(error)).font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

private struct PendingApprovalCard: View {
    let organisation: String
    let since: Date

    var body: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text("Waiting for \(organisation) to approve this iPhone").font(.title3.bold())
                .multilineTextAlignment(.center)
            Text("You can leave the app. We'll carry on as soon as it's approved.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text("Requested \(since.formatted(date: .omitted, time: .shortened))")
                .font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }
}

/// Localized wording for enrolment errors. The core keeps English text for logs and tests.
enum OnboardingText {
    static func title(_ e: EnrollmentError) -> String {
        switch e {
        case .empty: return String(localized: "Nothing was scanned")
        case .isOneTimePasswordQR: return String(localized: "That's a one-time password QR")
        case .isOrdinaryWebLink: return String(localized: "That's a web link, not a setup code")
        case .unsupportedVersion: return String(localized: "This setup code is newer than the app")
        case .missingField, .unrecognised: return String(localized: "This isn't a Gerbang setup code")
        case .badCode: return String(localized: "That code doesn't look right")
        case .expired: return String(localized: "This setup code has expired")
        }
    }

    static func remedy(_ e: EnrollmentError) -> String {
        switch e {
        case .empty, .unrecognised, .missingField:
            return String(localized: "Use the setup QR or code from your IT team's welcome email.")
        case .isOneTimePasswordQR:
            return String(localized: "It belongs in an authenticator app. For this phone, use the device setup QR from your IT team's welcome email.")
        case .isOrdinaryWebLink(let host):
            return String(localized: "\(host) is a normal website. Ask your IT team for the device setup QR or code.")
        case .unsupportedVersion:
            return String(localized: "Update Gerbang Trust from the App Store, then scan again.")
        case .badCode:
            return String(localized: "Codes are 8 letters and numbers, like K7QD-2M9X. Letters O and I aren't used.")
        case .expired:
            return String(localized: "Ask your IT team for a new code. Codes last 7 days.")
        }
    }
}

/// VisionKit live QR scanner. Calls back once with the first QR payload it reads.
struct QRScannerView: UIViewControllerRepresentable {
    let onFound: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFound: onFound) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                qualityLevel: .balanced,
                                                isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onFound: (String) -> Void
        private var done = false
        init(onFound: @escaping (String) -> Void) { self.onFound = onFound }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in items {
                if case .barcode(let code) = item, let payload = code.payloadStringValue {
                    done = true
                    scanner.stopScanning()
                    onFound(payload)
                    return
                }
            }
        }
    }
}
