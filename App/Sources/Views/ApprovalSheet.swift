import GerbangTrustCore
import SwiftUI

/// Number matching: the user must pick the number shown on the device they are signing
/// in from. A reflex tap on a prompt they didn't trigger can't approve anything.
struct ApprovalSheet: View {
    @Environment(AppModel.self) private var model
    let request: ApprovalRequest
    @State private var working = false

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "person.badge.shield.checkmark").font(.system(size: 44))
            Text("Is this you signing in?").font(.title2.bold())
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 4) {
                Text(request.application)
                if let location = request.approximateLocation {
                    Text("Near \(location)").foregroundStyle(.secondary)
                }
            }
            Text("Tap the number shown on the screen where you're signing in.").font(.subheadline).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 16) {
                ForEach(request.options, id: \.self) { number in
                    Button {
                        respond(number)
                    } label: {
                        Text("\(number)").font(.title.bold().monospacedDigit())
                            .frame(width: 80, height: 64)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Number \(number)")
                }
            }
            .disabled(working)

            Button("No, it wasn't me", role: .destructive) { respond(nil) }
                .disabled(working)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(request.lifetime - context.date.timeIntervalSince(request.createdAt)))
                Text("Expires in \(left) seconds").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        #if DEBUG
        // Lets UI tests act as the person who can see the other screen. Not in release builds.
        .overlay(alignment: .topLeading) {
            if ProcessInfo.processInfo.environment["GERBANG_UITEST"] == "1" {
                Text(verbatim: "\(request.numberOnSignInScreen)")
                    .font(.system(size: 1))
                    .foregroundStyle(.clear)
                    .accessibilityIdentifier("approval-number")
            }
        }
        #endif
        // Tall enough for longer languages (Japanese wraps to two lines).
        .presentationDetents([.fraction(0.62), .large])
    }

    private func respond(_ number: Int?) {
        working = true
        Task { await model.respond(chosenNumber: number) }
    }
}
