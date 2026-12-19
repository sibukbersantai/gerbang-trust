import SwiftUI
import UIKit

/// "Why is this blocked?" Names the rule, the device finding and what would fix it,
/// instead of "please check your access condition".
struct BlockedSheet: View {
    let explanation: BlockExplanation
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "hand.raised.fill").font(.largeTitle).foregroundStyle(.orange)
                        Text(explanation.title).font(.title3.bold())
                        Text(explanation.detail).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
                if let url = explanation.safariURL {
                    Section {
                        Button {
                            UIApplication.shared.open(url)
                            onClose()
                        } label: {
                            Label("Open in Safari", systemImage: "safari")
                        }
                    } footer: {
                        Text("For personal browsing. Safari isn't protected by Gerbang Trust.")
                    }
                }
                if !explanation.fixes.isEmpty {
                    Section("What you can do") {
                        ForEach(explanation.fixes, id: \.self) { fix in
                            Label(fix, systemImage: "checkmark.circle")
                        }
                    }
                }
                Section {
                    LabeledContent("Site", value: explanation.host)
                }
            }
            .navigationTitle("Why this site is blocked")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: onClose) } }
        }
        .presentationDetents([.medium, .large])
    }
}
