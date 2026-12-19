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
                            Label("Your IT team didn't approve this device. Ask them why, then try a new setup code.",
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
            .navigationTitle("Set up this device")
            .sheet(isPresented: $scanning) {
                // A wrong QR shows its error over the camera and scanning continues,
                // so the user doesn't have to tap Scan again.
                ZStack(alignment: .bottom) {
                    QRScannerView { payload in
                        model.submitEnrollment(payload)
                        if model.enrollmentError == nil { scanning = false }
                    }
                    .ignoresSafeArea()
                    if let error = model.enrollmentError {
                        ErrorCard(error: error)
                            .background(.regularMaterial, in: .rect(cornerRadius: 12))
                            .padding()
                    }
                }
            }
            .onOpenURL { model.submitEnrollment($0.absoluteString) }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "lock.shield").font(.system(size: 44)).foregroundStyle(.tint)
            Text("Use work sites safely on this device")
                .font(.title2.bold())
            Text("Setup takes about a minute. You only need this device.")
                .foregroundStyle(.secondary)
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 12) {
            StepRow(number: 1, text: "Scan the setup QR code or type the setup code from your IT team.")
            StepRow(number: 2, text: "We check this device's security settings. We don't read your photos, messages or files.")
            StepRow(number: 3, text: "Your IT team approves the device. This is often instant.")
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            if scannerAvailable {
                Button {
                    model.clearEnrollmentError()
                    scanning = true
                } label: {
                    Label("Scan setup QR code", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }

            HStack {
                TextField("Setup code (8 characters)", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    .focused($codeFocused)
                    .accessibilityIdentifier("setup-code")
                    // One tap clears a wrong code (standard iOS clear button).
                    .onAppear { UITextField.appearance().clearButtonMode = .whileEditing }
                    .submitLabel(.go)
                    .onSubmit { submitCode() }
                    // A complete code submits itself: no Continue tap needed.
                    .onChange(of: code) { _, new in
                        if EnrollmentParser.normaliseCode(new) != nil { submitCode() }
                    }
                // One tap for a code or link copied from the IT team's email; no paste prompt.
                PasteButton(payloadType: String.self) { strings in
                    guard let text = strings.first else { return }
                    Task { @MainActor in model.submitEnrollment(text) }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.capsule)
            }
            .padding(12)
            .background(.background.secondary, in: .rect(cornerRadius: 12))

            if !scannerAvailable {
                Text("No camera? Type the setup code instead.")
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
            Text("Waiting for your IT team to approve this device").font(.title3.bold())
                .multilineTextAlignment(.center)
            Text("Keep this screen open. Setup continues as soon as it's approved.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text("\(organisation) · requested \(since.formatted(date: .omitted, time: .shortened))")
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
        case .empty: return String(localized: "No setup code entered")
        case .isOneTimePasswordQR: return String(localized: "That's a sign-in code QR, not a setup QR")
        case .isOrdinaryWebLink: return String(localized: "That's a website link, not a setup QR")
        case .unsupportedVersion: return String(localized: "This app needs an update")
        case .missingField, .unrecognised: return String(localized: "That isn't a Gerbang Trust setup code")
        case .badCode: return String(localized: "Check the setup code")
        case .expired: return String(localized: "This setup code has expired")
        case .alreadyUsed: return String(localized: "This setup code was already used")
        case .accountLocked: return String(localized: "Your account is locked")
        case .cantReachServer: return String(localized: "Can't reach your organisation")
        }
    }

    static func remedy(_ e: EnrollmentError) -> String {
        switch e {
        case .empty, .unrecognised, .missingField:
            return String(localized: "Use the setup QR code or setup code your IT team sent you.")
        case .isOneTimePasswordQR:
            return String(localized: "Sign-in code QRs go in an authenticator app. To set up this device, use the setup QR code your IT team sent you.")
        case .isOrdinaryWebLink(let host):
            return String(localized: "This QR opens \(host). Ask your IT team for a setup QR code.")
        case .unsupportedVersion:
            return String(localized: "Update Gerbang Trust in the App Store, then scan the code again.")
        case .badCode:
            return String(localized: "Setup codes have 8 letters and numbers, like K7QD-2M9X.")
        case .expired, .alreadyUsed:
            return String(localized: "Ask your IT team for a new setup code.")
        case .accountLocked:
            return String(localized: "Contact your IT team to unlock your account, then try again.")
        case .cantReachServer(let host):
            return String(localized: "Check your internet connection and try again. If it keeps failing, tell your IT team that \(host) isn't answering.")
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
        private var lastPayload: String?
        init(onFound: @escaping (String) -> Void) { self.onFound = onFound }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in items {
                // Each different QR is tried once; holding the same wrong QR doesn't repeat the error.
                if case .barcode(let code) = item, let payload = code.payloadStringValue, payload != lastPayload {
                    lastPayload = payload
                    onFound(payload)
                    return
                }
            }
        }
    }
}
