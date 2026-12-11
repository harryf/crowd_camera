import SwiftUI

/// Every show on the phone.
struct ShowsView: View {
    @EnvironmentObject private var store: ShowStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.shows.isEmpty {
                    Text("No shows yet. Photos appear here after the first one.").foregroundStyle(.secondary)
                }
                ForEach(store.shows) { show in
                    NavigationLink {
                        ReviewView(showID: show.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(show.albumTitle).font(.headline)
                            Text("\(show.photos.count) photos, \(show.laughs) laughs, \(store.size(show)) MB"
                                 + (show.saved.isEmpty ? "" : ", in Photos"))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Shows")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// After the show: the photos, one look for all of them, and the way out to
/// Photos or the MacBook.
struct ReviewView: View {
    let showID: String
    @EnvironmentObject private var store: ShowStore
    @EnvironmentObject private var handover: Handover
    @Environment(\.dismiss) private var dismiss
    @State private var byScore = true
    @State private var sharing: Shared?
    @State private var askDelete = false
    @State private var place = ""

    struct Shared: Identifiable { let id = UUID(); let urls: [URL] }

    private var show: ShowRecord? { store.show(showID) }

    var body: some View {
        Group {
            if let show {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        venue(show)
                        LookControls(look: Binding(get: { show.look }, set: { change in
                            var edited = show; edited.look = change; store.save(edited)
                        }))
                        actions(show)
                        Picker("Order", selection: $byScore) {
                            Text("Best first").tag(true)
                            Text("In show order").tag(false)
                        }
                        .pickerStyle(.segmented)
                        grid(show)
                    }
                    .padding()
                }
                .navigationTitle(show.albumTitle)
                .onAppear { place = show.place ?? "" }
            } else {
                Text("This show is gone.").foregroundStyle(.secondary)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .destructiveAction) {
                Button("Delete show", role: .destructive) { askDelete = true }
            }
        }
        .confirmationDialog("Delete this show from the app? Copies in Photos stay.", isPresented: $askDelete, titleVisibility: .visible) {
            Button("Delete show", role: .destructive) {
                if let show { store.delete(show) }
                dismiss()
            }
        }
        .sheet(item: $sharing) { ShareSheet(items: $0.urls) }
    }

    private func venue(_ show: ShowRecord) -> some View {
        HStack {
            Image(systemName: "mappin.and.ellipse")
            TextField("Venue", text: $place)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
                .onSubmit {
                    var edited = show
                    edited.place = place.isEmpty ? nil : place
                    store.save(edited)
                    if let lat = show.latitude, let lon = show.longitude, !place.isEmpty {
                        Locator.remember(place, latitude: lat, longitude: lon)
                    }
                }
        }
    }

    private func actions(_ show: ShowRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    Task { await handover.saveToPhotos(show.id) }
                } label: {
                    Label(show.saved.isEmpty ? "Save to Photos" : "Save again", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                Button {
                    Task {
                        let urls = await handover.files(show.id)
                        if !urls.isEmpty { sharing = Shared(urls: urls) }
                    }
                } label: {
                    Label("AirDrop all", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(.black)
            }
            .disabled(handover.busy || show.photos.isEmpty)
            if handover.busy {
                ProgressView(value: Double(handover.done), total: Double(max(1, handover.total))) {
                    Text("Finishing photo \(handover.done) of \(handover.total)").font(.footnote)
                }
            } else if !handover.message.isEmpty {
                Text(handover.message).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func grid(_ show: ShowRecord) -> some View {
        let photos = byScore ? show.photos.sorted { $0.score > $1.score } : show.photos.sorted { $0.taken < $1.taken }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], spacing: 6) {
            ForEach(photos) { photo in
                NavigationLink {
                    PhotoView(showID: show.id, photoID: photo.id)
                } label: {
                    Thumb(show: show, photo: photo)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(alignment: .bottomLeading) {
                            if photo.look != nil {
                                Image(systemName: "slider.horizontal.3").font(.caption2).padding(4)
                                    .background(.black.opacity(0.6), in: Circle()).padding(4)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The controls of a look, used for a whole show and for one photo.
struct LookControls: View {
    @Binding var look: Look

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Look", selection: $look.preset) {
                ForEach(Look.Preset.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            if look.preset != .none {
                HStack {
                    Text("Strength").font(.subheadline)
                    Slider(value: $look.strength, in: 0...1, step: 0.1)
                }
            }
            HStack {
                Text("Brightness").font(.subheadline)
                Slider(value: $look.exposure, in: -1...1, step: 0.1)
            }
            Toggle("Crop in on the laughing faces", isOn: $look.crop)
                .font(.subheadline)
        }
    }
}

/// One photo, large, with its own look if wanted.
struct PhotoView: View {
    let showID: String
    let photoID: String
    @EnvironmentObject private var store: ShowStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let show = store.show(showID), let photo = show.photos.first(where: { $0.id == photoID }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Thumb(show: show, photo: photo, side: 1200, square: false)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    Text(LookEngine.caption(photo: photo, show: show)).font(.footnote).foregroundStyle(.secondary)
                    Toggle("Own look for this photo", isOn: Binding(
                        get: { photo.look != nil },
                        set: { own in change(show, photo) { $0.look = own ? show.look : nil } }))
                    if photo.look != nil {
                        LookControls(look: Binding(get: { photo.look ?? show.look },
                                                   set: { look in change(show, photo) { $0.look = look } }))
                    }
                    Button("Delete photo", role: .destructive) {
                        var edited = show
                        edited.photos.removeAll { $0.id == photo.id }
                        store.erase([photo.id], in: show)
                        store.save(edited)
                        dismiss()
                    }
                }
                .padding()
            }
            .navigationBarTitleDisplayMode(.inline)
        } else {
            Text("This photo is gone.").foregroundStyle(.secondary)
        }
    }

    private func change(_ show: ShowRecord, _ photo: PhotoRecord, _ edit: (inout PhotoRecord) -> Void) {
        var edited = show
        guard let index = edited.photos.firstIndex(where: { $0.id == photo.id }) else { return }
        edit(&edited.photos[index])
        store.save(edited)
    }
}

/// A finished picture, loaded off the main thread.
struct Thumb: View {
    let show: ShowRecord
    let photo: PhotoRecord
    var side = 420
    /// Square tile for the grid, or the whole picture.
    var square = true
    @EnvironmentObject private var store: ShowStore
    @State private var image: UIImage?

    var body: some View {
        Group {
            if square {
                Color.white.opacity(0.06)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
                    .clipped()
            } else if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.white.opacity(0.06).aspectRatio(0.75, contentMode: .fit)
            }
        }
        .task(id: "\(photo.id)\(show.look(for: photo))") {
            image = await store.thumbnail(photo, in: show, side: side)
        }
    }
}
