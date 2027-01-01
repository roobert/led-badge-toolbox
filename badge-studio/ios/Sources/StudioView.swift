import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct StudioView: View {
    @StateObject private var editor = Editor()
    @StateObject private var radio = Radio(.upload)
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @State private var showGallery = false
    @State private var importing = false
    @State private var exporting = false
    @State private var photo: PhotosPickerItem?
    @State private var document: ArtDocument?
    @State private var problem: String?
    private struct Review: Identifiable {
        let id = UUID()
        let snapshot: Animation
    }

    @State private var review: Review?
    @State private var zoom = false

    private var art: Animation { editor.art }
    private var title: String {
        switch editor.tool {
        case .gallery: editor.selected?.name ?? "Gallery"
        case .marquee: "Scrolling text"
        case .image: "Imported image"
        case .draw: "Drawing"
        }
    }

    var body: some View {
        NavigationStack {
            List {
                preview
                Section {
                    toolPicker
                    settings
                }
                Section("Files") {
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("Choose photo or GIF", systemImage: "photo")
                    }
                    Button("Open image or .badge file", systemImage: "folder") { importing = true }
                    Menu("Export", systemImage: "square.and.arrow.up") {
                        Button("Badge file · \(art.transferCount) frames") {
                            save { try ArtDocument(playlist: art.loops) }
                        }
                        Button("Current frame as PNG") {
                            save { try ArtDocument(images: [art.frame], gif: false) }
                        }
                        Button("Current loop as GIF") {
                            save { try ArtDocument(images: art.loops[art.slot], gif: true) }
                        }
                    }
                }
            }
            .navigationTitle("Badge Studio")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Undo", systemImage: "arrow.uturn.backward") { editor.undo() }
                        .disabled(!editor.canUndo)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Send", systemImage: "paperplane.fill") {
                        editor.playing = false
                        review = Review(snapshot: art)
                    }.labelStyle(.titleAndIcon)
                }
            }
            .sheet(isPresented: $showGallery) { GalleryView(editor: editor) }
            .sheet(item: $review) { current in
                SendView(art: current.snapshot, radio: radio)
            }
            .sheet(isPresented: $zoom) { DetailEditor(editor: editor) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.image, ArtDocument.badgeType]) { result in
                do { try editor.load(result.get()) }
                catch { problem = error.localizedDescription }
            }
            .fileExporter(isPresented: $exporting, document: document,
                          contentType: document?.type ?? .data, defaultFilename: title) { result in
                if case .failure(let error) = result { problem = error.localizedDescription }
            }
            .alert("Artwork", isPresented: Binding(get: { problem != nil }, set: { _ in problem = nil })) {
                Button("OK") { problem = nil }
            } message: { Text(problem ?? "") }
            .task(id: photo) { await loadPhoto() }
            .task(id: editor.playing && phase == .active) {
                guard editor.playing && phase == .active else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(1000 / Animation.framesPerSecond)) } catch { break }
                    if editor.playing && phase == .active { editor.step() }
                }
            }
            .onChange(of: phase) { _, value in
                if value == .background { radio.stopScan() }
            }
        }
        .tint(scheme == .dark ? .orange : Color(red: 0.72, green: 0.26, blue: 0.03))
    }

    private var preview: some View {
        Section {
            VStack(spacing: 12) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Text("Frame \(art.index + 1) / \(art.count)").font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("framePosition")
                }
                .padding(.horizontal, 12)
                Matrix(frame: art.frame, tint: .orange,
                       edit: editor.tool == .draw && !editor.playing ? editor.paint : nil)
                if art.loops.count > 1 {
                    Picker("Message", selection: Binding(get: { art.slot }, set: { editor.select(slot: $0) })) {
                        ForEach(art.loops.indices, id: \.self) { Text("Slot \($0 + 1)").tag($0) }
                    }.pickerStyle(.segmented)
                }
                Playback(editor: editor)
                if editor.tool == .draw {
                    Button("Enlarge drawing", systemImage: "arrow.up.left.and.arrow.down.right") {
                        editor.playing = false
                        zoom = true
                    }.buttonStyle(.bordered)
                } else {
                    Button("Edit all frames", systemImage: "pencil") { editor.edit() }
                        .buttonStyle(.bordered)
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 4, trailing: 0))
        }
    }

    private var toolPicker: some View {
        HStack {
            Button("Gallery", systemImage: "square.grid.2x2") { showGallery = true }
            Spacer()
            Button("Text", systemImage: "textformat") { editor.marquee() }
            Spacer()
            Button("New", systemImage: "plus") { editor.blank() }
        }
        .font(.subheadline.weight(.medium))
        .buttonStyle(.borderless)
    }

    @ViewBuilder private var settings: some View {
        switch editor.tool {
        case .gallery:
            if let item = editor.selected {
                Text(item.description).foregroundStyle(.secondary).font(.subheadline)
                if item.id == Int(CAT) || item.id == Int(DISSOLVE) {
                    TextField("Word", text: $editor.word)
                        .textInputAutocapitalization(.characters)
                        .onChange(of: editor.word) { editor.regenerate() }
                }
                HStack {
                    if item.id != Int(BATTERY) {
                        Button(item.a[editor.a % item.a.count]) { editor.toggle(Int(KEY_A)) }
                    }
                    Spacer()
                    Button(item.b[editor.b % item.b.count]) { editor.toggle(Int(KEY_B)) }
                }.buttonStyle(.bordered)
            }
        case .marquee:
            Picker("Direction", selection: $editor.mode) {
                Text("Across").tag(0)
                Text("Vertical").tag(1)
                Text("Two lines").tag(2)
                Text("Opposite").tag(3)
            }.onChange(of: editor.mode) { editor.regenerate() }
            ForEach(0..<(editor.mode < 2 ? 1 : 2), id: \.self) { index in
                TextField("Line \(index + 1)", text: $editor.lines[index])
                    .textInputAutocapitalization(.characters)
                    .onChange(of: editor.lines[index]) { _, new in
                        editor.lines[index] = String(new.prefix(Int(MESSAGE_SIZE) - 1))
                        editor.regenerate()
                    }
            }
        case .image:
            HStack {
                Text("Threshold")
                Slider(value: $editor.threshold, in: 1...255, step: 1)
                    .onChange(of: editor.threshold) { editor.regenerate() }
            }
            Toggle("Invert", isOn: $editor.invert).onChange(of: editor.invert) { editor.regenerate() }
        case .draw:
            Text("Pause, then drag across the LEDs. Start on a lit pixel to erase.")
                .font(.footnote).foregroundStyle(.secondary)
            drawingTools
        }
    }

    private var drawingTools: some View {
        HStack {
            if art.loops.count == 1 {
                Button("Add", systemImage: "plus") { editor.add(copy: false) }.disabled(!art.canAddFrame)
                Spacer()
                Button("Copy", systemImage: "plus.square.on.square") { editor.add(copy: true) }.disabled(!art.canAddFrame)
                Spacer()
                Button("Remove", systemImage: "trash", role: .destructive) { editor.remove() }
                    .disabled(art.count == 1)
                Spacer()
            }
            Button("Clear", systemImage: "eraser") { editor.clear() }
        }
        .disabled(editor.playing)
        .buttonStyle(.bordered)
        .labelStyle(.iconOnly)
    }

    private func save(_ create: () throws -> ArtDocument) {
        do {
            document = try create()
            exporting = true
        } catch { problem = error.localizedDescription }
    }

    private func loadPhoto() async {
        guard let photo else { return }
        do {
            guard let data = try await photo.loadTransferable(type: Data.self),
                  data.count <= 16 * 1024 * 1024 else { throw ArtError.image }
            try Task.checkCancellation()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: url) }
            try data.write(to: url)
            try editor.load(url)
        } catch is CancellationError { return }
        catch { problem = error.localizedDescription }
        self.photo = nil
    }
}

struct Playback: View {
    @ObservedObject var editor: Editor

    var body: some View {
        if editor.art.count > 1 {
            HStack(spacing: 12) {
                Button("Previous", systemImage: "backward.end.fill") {
                    editor.playing = false
                    editor.step(-1)
                }
                Button(editor.playing ? "Pause" : "Play", systemImage: editor.playing ? "pause.fill" : "play.fill") {
                    editor.playing.toggle()
                }
                Slider(value: Binding(get: { Double(editor.art.index) },
                                      set: { editor.select(frame: Int($0)) }),
                       in: 0...Double(max(1, editor.art.count - 1)), step: 1)
                    .accessibilityLabel("Current frame")
                Button("Next", systemImage: "forward.end.fill") {
                    editor.playing = false
                    editor.step()
                }
            }.labelStyle(.iconOnly).buttonStyle(.borderless)
            if editor.tool == .draw {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(0..<editor.art.count, id: \.self) { index in
                                Button {
                                    editor.select(frame: index)
                                } label: {
                                    VStack(spacing: 3) {
                                        Matrix(frame: editor.art.loops[editor.art.slot][index], tint: .orange)
                                            .frame(width: 108)
                                        Text("\(index + 1)").font(.caption.monospacedDigit())
                                    }
                                    .padding(3)
                                    .background(index == editor.art.index ? Color.orange.opacity(0.22) : .clear,
                                                in: RoundedRectangle(cornerRadius: 12))
                                }
                                .buttonStyle(.plain)
                                .id(index)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: editor.art.index) { _, index in reader.scrollTo(index, anchor: .center) }
                }
            }
        }
    }
}

struct DetailEditor: View {
    @ObservedObject var editor: Editor
    @Environment(\.dismiss) private var dismiss
    @State private var section = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Matrix(frame: editor.art.frame, tint: .orange)
                    Picker("Columns", selection: $section) {
                        ForEach(0..<4) { part in
                            Text("\(part * 11 + 1)–\(part * 11 + 11)").tag(part)
                        }
                    }.pickerStyle(.segmented)
                    Matrix(frame: editor.art.frame, tint: .orange, edit: editor.paint,
                           firstColumn: section * 11, columns: 11)
                    HStack {
                        Button("Previous", systemImage: "chevron.left") { editor.step(-1) }
                        Spacer()
                        Button("Next", systemImage: "chevron.right") { editor.step() }
                    }
                    .disabled(editor.art.count == 1)
                    .buttonStyle(.bordered)
                }
                .padding()
            }
            .navigationTitle("Frame \(editor.art.index + 1) of \(editor.art.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Undo") { editor.undo() }.disabled(!editor.canUndo)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
