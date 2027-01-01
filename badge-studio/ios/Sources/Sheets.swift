import SwiftUI

struct GalleryView: View {
    @ObservedObject var editor: Editor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(SceneItem.library) { item in
                Button {
                    editor.open(item)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(item.name).font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        let frames = SceneFactory.gallery(item)[0]
                        Matrix(frame: frames[item.sample % frames.count], tint: .orange)
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("Gallery")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

struct SendView: View {
    let art: Animation
    @ObservedObject var radio: Radio
    @Environment(\.dismiss) private var dismiss
    @State private var payload: Data?
    @State private var selected: BadgeLink?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Matrix(frame: art.frame, tint: .orange)
                    LabeledContent("Frames to send", value: "\(art.transferCount)")
                    if art.loops.count > 1 {
                        Text("All three messages will be sent. Switch messages on the badge.")
                    } else if art.count != art.transferCount {
                        Text("Your \(art.count) frames will be resampled to \(art.transferCount) for Bluetooth. Your original stays in the editor.")
                    }
                    if payload == nil {
                        Text("The animation cannot be encoded for this badge.").foregroundStyle(.red)
                    }
                }
                Section {
                    ScanControl(radio: radio)
                    ForEach(radio.badges) { link in
                        BadgeRow(link: link) {
                            if link.phase == .ready {
                                Button("Send to \(link.name)", systemImage: "paperplane.fill") {
                                    selected = link
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(payload == nil)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Send to badge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onAppear { payload = BluetoothBytes(art.loops) }
            .onDisappear { radio.stopScan() }
            .alert("Replace the animation on \(selected?.name ?? "this badge")?",
                   isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
                   presenting: selected) { link in
                Button("Cancel", role: .cancel) {}
                Button("Send", role: .destructive) {
                    if let payload { link.upload(payload) }
                }
            } message: { _ in
                Text("This writes \(art.transferCount) frames. Keep Studio open until the upload finishes.")
            }
        }
    }
}
