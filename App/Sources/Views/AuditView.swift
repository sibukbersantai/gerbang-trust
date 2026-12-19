import SwiftUI

struct AuditView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section {
                Label(model.auditChainIntact ? "This log hasn't been changed" : "This log was changed after it was written",
                      systemImage: model.auditChainIntact ? "checkmark.seal" : "xmark.seal")
                    .foregroundStyle(model.auditChainIntact ? .green : .red)
            }
            Section {
                ForEach(model.audit.entries.reversed(), id: \.index) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.event).font(.footnote)
                        Text("\(entry.timestamp.formatted(date: .omitted, time: .standard)) · \(entry.hash.prefix(4).map { String(format: "%02x", $0) }.joined())")
                            .font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Activity log")
    }
}
