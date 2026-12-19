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
            Text("Are you signing in?").font(.title2.bold())
            VStack(spacing: 4) {
                Text(request.application)
                if let location = request.approximateLocation {
                    Text("Near \(location)").foregroundStyle(.secondary)
                }
            }
            Text("Pick the number shown on that screen.").font(.subheadline)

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

            Button("It wasn't me", role: .destructive) { respond(nil) }
                .disabled(working)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(request.lifetime - context.date.timeIntervalSince(request.createdAt)))
                Text("Expires in \(left)s").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .presentationDetents([.medium])
    }

    private func respond(_ number: Int?) {
        working = true
        Task { await model.respond(chosenNumber: number) }
    }
}
