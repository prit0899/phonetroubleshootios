//
//  CleanUpView.swift
//  phoneTroubleshoot
//
//  Action-based "Clean Up" tab: real device storage, real app-cache clearing, and real
//  photo-library cleanup (large videos + screenshots) with one-tap delete.
//
//  iOS reality: an app can read total/free disk space and clear ITS OWN cache, and — with
//  permission — manage the user's photo library. It cannot touch other apps' files or
//  "boost" RAM, so those Android-cleaner features are deliberately absent.
//

import SwiftUI
import Photos
import Combine
import UniformTypeIdentifiers

// MARK: - Device storage / cache helpers

nonisolated enum DeviceStorage {
    /// Real on-device capacity in bytes.
    static func usage() -> (used: Int64, free: Int64, total: Int64)? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let v = try? url.resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey
        ]),
            let total = v.volumeTotalCapacity,
            let free = v.volumeAvailableCapacityForImportantUsage
        else { return nil }
        let totalBytes = Int64(total)
        return (used: max(0, totalBytes - free), free: free, total: totalBytes)
    }
}

nonisolated enum AppCache {
    private static var dirs: [URL] {
        let fm = FileManager.default
        var result: [URL] = [fm.temporaryDirectory]
        if let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first { result.append(caches) }
        return result
    }

    static func currentSize() -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for dir in dirs {
            guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { continue }
            for case let url as URL in e {
                let size = (try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0
                total += Int64(size)
            }
        }
        return total
    }

    static func clear() {
        let fm = FileManager.default
        for dir in dirs {
            if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for item in items { try? fm.removeItem(at: item) }
            }
        }
        URLCache.shared.removeAllCachedResponses()
    }
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

// MARK: - Storage breakdown (segmented bar)

/// What an iOS app can actually measure: total/free (device), this app's footprint, and —
/// with Photos permission — photo and video sizes. Everything else is grouped as
/// "Apps & system" because the sandbox hides other apps' and the OS's per-category usage.
struct StorageBreakdown {
    let total: Int64
    let free: Int64
    let thisApp: Int64
    let photos: Int64
    let videos: Int64
    let photosKnown: Bool

    var used: Int64 { max(0, total - free) }
    var other: Int64 { max(0, used - thisApp - photos - videos) }
}

nonisolated enum StorageInfo {
    static func capacity() -> (total: Int64, free: Int64) {
        guard let u = DeviceStorage.usage() else { return (0, 0) }
        return (u.total, u.free)
    }

    /// This app's whole sandbox footprint.
    static func appSize() -> Int64 { directorySize(URL(fileURLWithPath: NSHomeDirectory())) }

    /// Real photo vs. video bytes across the user's library (requires authorization).
    static func photoSizes() -> (photos: Int64, videos: Int64) {
        let all = PHAsset.fetchAssets(with: PHFetchOptions())
        var p: Int64 = 0, v: Int64 = 0
        all.enumerateObjects { asset, _, _ in
            let size = PhotoCleanupViewModel.assetSize(asset)
            if asset.mediaType == .video { v += size } else { p += size }
        }
        return (p, v)
    }

    static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in e {
            total += Int64((try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}

@MainActor
final class StorageViewModel: ObservableObject {
    @Published var breakdown: StorageBreakdown?

    func load() async {
        let includePhotos = [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        breakdown = await Task.detached(priority: .userInitiated) { () -> StorageBreakdown in
            let cap = StorageInfo.capacity()
            let app = StorageInfo.appSize()
            var photos: Int64 = 0, videos: Int64 = 0
            if includePhotos { (photos, videos) = StorageInfo.photoSizes() }
            return StorageBreakdown(total: cap.total, free: cap.free, thisApp: app,
                                    photos: photos, videos: videos, photosKnown: includePhotos)
        }.value
    }

    func includePhotos() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        if status == .authorized || status == .limited { await load() }
    }
}

/// iOS Settings-style segmented capacity bar.
struct StorageBar: View {
    let segments: [(color: Color, value: Int64)]
    let total: Int64

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    seg.color.frame(width: width(seg.value, geo.size.width))
                }
            }
        }
        .frame(height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func width(_ value: Int64, _ full: CGFloat) -> CGFloat {
        guard total > 0, value > 0 else { return 0 }
        return max(2, full * CGFloat(value) / CGFloat(total))
    }
}

// MARK: - Clean Up screen

struct CleanUpView: View {
    @StateObject private var storageVM = StorageViewModel()
    @State private var cacheSize: Int64 = 0
    @State private var isClearing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppTheme.largePadding) {
                    storageCard
                    cacheCard
                    photoSection
                    moreSection
                }
                .padding(AppTheme.standardPadding)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Clean Up")
            .navigationDestination(for: CleanupRoute.self) { route in
                switch route {
                case .photos(let category): PhotoCleanupView(category: category)
                case .duplicates: DuplicatePhotosView()
                case .largeFiles: LargeFilesView()
                }
            }
            .task {
                cacheSize = AppCache.currentSize()
                await storageVM.load()
            }
        }
    }

    // MARK: Storage gauge

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            Text("iPhone Storage")
                .font(AppTheme.headingFont)

            if let b = storageVM.breakdown {
                StorageBar(segments: [
                    (.blue, b.thisApp),
                    (.yellow, b.photos),
                    (.purple, b.videos),
                    (Color(.systemGray2), b.other),
                    (Color(.systemGray5), b.free),
                ], total: b.total)

                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading),
                                    GridItem(.flexible(), alignment: .leading)], spacing: 8) {
                    legendItem(.blue, "This app", b.thisApp, show: true)
                    legendItem(.yellow, "Photos", b.photos, show: b.photosKnown)
                    legendItem(.purple, "Videos", b.videos, show: b.photosKnown)
                    legendItem(Color(.systemGray2), "Apps & system", b.other, show: true)
                    legendItem(Color(.systemGray5), "Free", b.free, show: true)
                }

                Text("\(formatBytes(b.free)) free of \(formatBytes(b.total))")
                    .font(AppTheme.captionFont)
                    .foregroundStyle(.secondary)

                if !b.photosKnown {
                    Button {
                        Task { await storageVM.includePhotos() }
                    } label: {
                        Label("Break out Photos & Videos", systemImage: "photo.on.rectangle.angled")
                            .font(AppTheme.captionFont)
                    }
                }

                Text("iOS lets apps measure Photos and this app exactly; other apps and the system are grouped together.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Calculating…").font(AppTheme.captionFont).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    @ViewBuilder
    private func legendItem(_ color: Color, _ label: String, _ value: Int64, show: Bool) -> some View {
        if show {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
                Text(label).font(.caption)
                Spacer(minLength: 4)
                Text(formatBytes(value)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Cache

    private var cacheCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            HStack {
                IconBadge(systemName: "trash.fill", color: .blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("App cache")
                        .font(AppTheme.bodyFont)
                    Text("Temporary files this app has stored")
                        .font(AppTheme.captionFont)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(formatBytes(cacheSize))
                    .font(AppTheme.bodyFont.weight(.semibold))
            }

            Button {
                isClearing = true
                Task {
                    await Task.detached { AppCache.clear() }.value
                    cacheSize = AppCache.currentSize()
                    await storageVM.load()
                    isClearing = false
                }
            } label: {
                HStack {
                    if isClearing { ProgressView().tint(.white) }
                    Text(isClearing ? "Clearing…" : "Clear cache")
                }
            }
            .primaryButtonStyle(isEnabled: cacheSize > 0 && !isClearing)
            .disabled(cacheSize == 0 || isClearing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // MARK: Photos

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            Text("Free up space in Photos")
                .font(AppTheme.headingFont)

            NavigationLink(value: CleanupRoute.photos(.largeVideos)) {
                photoRow(icon: "video.fill", title: "Large videos",
                         subtitle: "Videos are usually the biggest space users", color: .purple)
            }

            Divider()

            NavigationLink(value: CleanupRoute.photos(.largePhotos)) {
                photoRow(icon: "photo.fill", title: "Large photos",
                         subtitle: "Your biggest pictures, largest first", color: .orange)
            }

            Divider()

            NavigationLink(value: CleanupRoute.duplicates) {
                photoRow(icon: "square.on.square", title: "Duplicate photos",
                         subtitle: "Find copies and keep just one", color: .teal)
            }

            Divider()

            NavigationLink(value: CleanupRoute.photos(.screenshots)) {
                photoRow(icon: "camera.viewfinder", title: "Screenshots",
                         subtitle: "Screen pictures that pile up over time", color: .blue)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var moreSection: some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            Text("More cleanup")
                .font(AppTheme.headingFont)

            NavigationLink(value: CleanupRoute.largeFiles) {
                photoRow(icon: "folder.fill", title: "Large files",
                         subtitle: "Pick a folder in Files to find big files", color: .indigo)
            }

            Divider()

            Button {
                openWhatsApp()
            } label: {
                photoRow(icon: "message.fill", title: "WhatsApp storage",
                         subtitle: "Opens WhatsApp’s own Manage Storage (iOS can’t clean it from here)",
                         color: .green)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func openWhatsApp() {
        guard let app = URL(string: "whatsapp://app") else { return }
        UIApplication.shared.open(app) { success in
            if !success, let store = URL(string: "https://apps.apple.com/app/id310633997") {
                UIApplication.shared.open(store)
            }
        }
    }

    private func photoRow(icon: String, title: String, subtitle: String, color: Color = .blue) -> some View {
        HStack(spacing: 14) {
            IconBadge(systemName: icon, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(AppTheme.bodyFont).foregroundStyle(.primary)
                Text(subtitle).font(AppTheme.captionFont).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Photo cleanup

enum CleanupRoute: Hashable {
    case photos(PhotoCategory)
    case duplicates
    case largeFiles
}

nonisolated enum PhotoCategory: Hashable {
    case largeVideos, largePhotos, screenshots

    var title: String {
        switch self {
        case .largeVideos: return "Large videos"
        case .largePhotos: return "Large photos"
        case .screenshots: return "Screenshots"
        }
    }

    func fetch() -> PHFetchResult<PHAsset> {
        switch self {
        case .largeVideos:
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
            return PHAsset.fetchAssets(with: options)
        case .largePhotos:
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            return PHAsset.fetchAssets(with: options)
        case .screenshots:
            let albums = PHAssetCollection.fetchAssetCollections(
                with: .smartAlbum, subtype: .smartAlbumScreenshots, options: nil)
            guard let album = albums.firstObject else {
                let empty = PHFetchOptions()
                empty.predicate = NSPredicate(value: false)
                return PHAsset.fetchAssets(with: empty)
            }
            return PHAsset.fetchAssets(in: album, options: nil)
        }
    }
}

@MainActor
final class PhotoCleanupViewModel: ObservableObject {
    struct Item: Identifiable {
        let id: String
        let asset: PHAsset
        let size: Int64
    }

    @Published var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var items: [Item] = []
    @Published var selected: Set<String> = []
    @Published var loading = false

    let category: PhotoCategory
    init(category: PhotoCategory) { self.category = category }

    var selectedSize: Int64 { items.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func start() async {
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard status == .authorized || status == .limited else { return }
        await load()
    }

    func load() async {
        loading = true
        let category = self.category
        let loaded: [Item] = await Task.detached(priority: .userInitiated) {
            let result = category.fetch()
            var items: [Item] = []
            result.enumerateObjects { asset, _, _ in
                items.append(Item(id: asset.localIdentifier, asset: asset, size: Self.assetSize(asset)))
            }
            return items.sorted { $0.size > $1.size }
        }.value
        items = loaded
        loading = false
    }

    func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    func deleteSelected() async {
        let assets = items.filter { selected.contains($0.id) }.map(\.asset)
        guard !assets.isEmpty else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }
            selected.removeAll()
            await load()
        } catch {
            // User cancelled the system delete confirmation, or it failed — nothing to do.
        }
    }

    /// Real byte size of an asset's underlying files. `fileSize` is an undocumented but
    /// widely used PHAssetResource key; acceptable for an internal tool.
    nonisolated static func assetSize(_ asset: PHAsset) -> Int64 {
        var total: Int64 = 0
        for resource in PHAssetResource.assetResources(for: asset) {
            if let bytes = resource.value(forKey: "fileSize") as? Int64 { total += bytes }
            else if let bytes = resource.value(forKey: "fileSize") as? Int { total += Int64(bytes) }
        }
        return total
    }
}

struct PhotoCleanupView: View {
    @StateObject private var model: PhotoCleanupViewModel

    init(category: PhotoCategory) {
        _model = StateObject(wrappedValue: PhotoCleanupViewModel(category: category))
    }

    var body: some View {
        Group {
            switch model.status {
            case .authorized, .limited:
                content
            case .denied, .restricted:
                permissionDenied
            default:
                ProgressView()
            }
        }
        .navigationTitle(model.category.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.start() }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if model.loading {
                Spacer()
                ProgressView("Scanning your library…")
                Spacer()
            } else if model.items.isEmpty {
                emptyState
            } else {
                summaryBar
                List {
                    ForEach(model.items) { item in
                        HStack(spacing: 12) {
                            PhotoThumbnail(asset: item.asset)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(formatBytes(item.size)).font(AppTheme.bodyFont)
                                Text(item.asset.creationDate.map { dateString($0) } ?? "")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: model.selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title2)
                                .foregroundStyle(model.selected.contains(item.id) ? .blue : .secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { model.toggle(item.id) }
                    }
                }
                .listStyle(.plain)
                deleteBar
            }
        }
    }

    private var summaryBar: some View {
        HStack {
            Text("\(model.items.count) items")
            Spacer()
            Text(formatBytes(model.items.reduce(0) { $0 + $1.size }) + " total")
        }
        .font(AppTheme.captionFont)
        .foregroundStyle(.secondary)
        .padding(.horizontal).padding(.vertical, 8)
    }

    private var deleteBar: some View {
        VStack {
            Button {
                Task { await model.deleteSelected() }
            } label: {
                Text(model.selected.isEmpty
                     ? "Select items to delete"
                     : "Delete \(model.selected.count) · free \(formatBytes(model.selectedSize))")
                .frame(maxWidth: .infinity)
            }
            .primaryButtonStyle(backgroundColor: .red, isEnabled: !model.selected.isEmpty)
            .disabled(model.selected.isEmpty)
        }
        .padding(AppTheme.standardPadding)
        .background(.bar)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "checkmark.circle").font(.system(size: 56)).foregroundStyle(.green)
            Text("Nothing to clean here").font(AppTheme.headingFont)
            Text("No \(model.category.title.lowercased()) were found.")
                .font(AppTheme.captionFont).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var permissionDenied: some View {
        VStack(spacing: AppTheme.standardPadding) {
            Image(systemName: "lock.fill").font(.system(size: 56)).foregroundStyle(.secondary)
            Text("Photos access is off").font(AppTheme.headingFont)
            Text("To find and remove large videos and screenshots, allow Photos access.")
                .font(AppTheme.captionFont).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .primaryButtonStyle()
        }
        .padding(AppTheme.largePadding)
    }

    private func dateString(_ date: Date) -> String {
        let f = DateFormatter(); f.dateStyle = .medium; return f.string(from: date)
    }
}

struct PhotoThumbnail: View {
    let asset: PHAsset
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color(.systemGray5)
            }
        }
        .frame(width: 56, height: 56)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .bottomTrailing) {
            if asset.mediaType == .video {
                Image(systemName: "play.fill")
                    .font(.caption2).foregroundStyle(.white)
                    .padding(3).background(Circle().fill(.black.opacity(0.5))).padding(2)
            }
        }
        .task { await load() }
    }

    private func load() async {
        let manager = PHImageManager.default()
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat   // single callback (no progressive low-res)
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        image = await withCheckedContinuation { cont in
            manager.requestImage(for: asset,
                                 targetSize: CGSize(width: 112, height: 112),
                                 contentMode: .aspectFill,
                                 options: options) { img, _ in
                cont.resume(returning: img)
            }
        }
    }
}

// MARK: - Duplicate photos

/// Pure, testable exact-duplicate grouping. Two photos are treated as duplicates when they
/// share identical pixel dimensions AND identical byte size (a cheap, metadata-only signal
/// that catches re-saved images and bursts without slow pixel hashing).
nonisolated enum PhotoDuplicateFinder {
    struct Item {
        let id: String
        let width: Int
        let height: Int
        let size: Int64
        init(id: String, width: Int, height: Int, size: Int64) {
            self.id = id; self.width = width; self.height = height; self.size = size
        }
    }

    /// Returns groups of ids that are duplicates of each other (2+ members each),
    /// in first-seen order.
    static func groups(from items: [Item]) -> [[String]] {
        var buckets: [String: [String]] = [:]
        var order: [String] = []
        for item in items {
            let key = "\(item.width)x\(item.height)|\(item.size)"
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(item.id)
        }
        return order.compactMap { buckets[$0] }.filter { $0.count >= 2 }
    }
}

@MainActor
final class DuplicatePhotosViewModel: ObservableObject {
    struct Group: Identifiable {
        let id: String
        let assets: [PHAsset]
        let unitSize: Int64
    }

    @Published var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var groups: [Group] = []
    @Published var selected: Set<String> = []
    @Published var loading = false

    var selectedSize: Int64 {
        groups.reduce(0) { sum, group in
            sum + group.unitSize * Int64(group.assets.filter { selected.contains($0.localIdentifier) }.count)
        }
    }

    func start() async {
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard status == .authorized || status == .limited else { return }
        await load()
    }

    func load() async {
        loading = true
        let found: [Group] = await Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            let assets = PHAsset.fetchAssets(with: options)

            var assetByID: [String: PHAsset] = [:]
            var sizeByID: [String: Int64] = [:]
            var items: [PhotoDuplicateFinder.Item] = []
            assets.enumerateObjects { asset, _, _ in
                let size = PhotoCleanupViewModel.assetSize(asset)
                let id = asset.localIdentifier
                assetByID[id] = asset
                sizeByID[id] = size
                items.append(.init(id: id, width: asset.pixelWidth, height: asset.pixelHeight, size: size))
            }

            return PhotoDuplicateFinder.groups(from: items).map { ids -> Group in
                Group(id: ids.first ?? UUID().uuidString,
                      assets: ids.compactMap { assetByID[$0] },
                      unitSize: sizeByID[ids.first ?? ""] ?? 0)
            }
            .sorted { ($0.unitSize * Int64($0.assets.count)) > ($1.unitSize * Int64($1.assets.count)) }
        }.value

        groups = found
        // Pre-select every copy except the first in each group (keep one, delete the rest).
        selected = Set(found.flatMap { $0.assets.dropFirst().map(\.localIdentifier) })
        loading = false
    }

    func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    func deleteSelected() async {
        let assets = groups.flatMap(\.assets).filter { selected.contains($0.localIdentifier) }
        guard !assets.isEmpty else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSArray)
            }
            selected.removeAll()
            await load()
        } catch { }
    }
}

struct DuplicatePhotosView: View {
    @StateObject private var model = DuplicatePhotosViewModel()

    var body: some View {
        Group {
            switch model.status {
            case .authorized, .limited: content
            case .denied, .restricted: PhotosDeniedView(message: "To find duplicate photos, allow Photos access.")
            default: ProgressView()
            }
        }
        .navigationTitle("Duplicate photos")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.start() }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if model.loading {
                Spacer(); ProgressView("Scanning your library…"); Spacer()
            } else if model.groups.isEmpty {
                emptyState
            } else {
                HStack {
                    Text("\(model.groups.count) duplicate sets")
                    Spacer()
                    Text("Selected: \(formatBytes(model.selectedSize))")
                }
                .font(AppTheme.captionFont).foregroundStyle(.secondary)
                .padding(.horizontal).padding(.vertical, 8)

                List {
                    ForEach(model.groups) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(group.assets.count) copies · \(formatBytes(group.unitSize)) each")
                                .font(.caption).foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(group.assets, id: \.localIdentifier) { asset in
                                        thumb(asset)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.plain)

                deleteBar
            }
        }
    }

    private func thumb(_ asset: PHAsset) -> some View {
        let isSelected = model.selected.contains(asset.localIdentifier)
        return PhotoThumbnail(asset: asset)
            .overlay(alignment: .topTrailing) {
                Image(systemName: isSelected ? "minus.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(isSelected ? .red : .green)
                    .background(Circle().fill(.white).padding(2))
                    .padding(2)
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8).stroke(Color.red, lineWidth: 2)
                }
            }
            .onTapGesture { model.toggle(asset.localIdentifier) }
    }

    private var deleteBar: some View {
        Button {
            Task { await model.deleteSelected() }
        } label: {
            Text(model.selected.isEmpty
                 ? "Select copies to delete"
                 : "Delete \(model.selected.count) · free \(formatBytes(model.selectedSize))")
            .frame(maxWidth: .infinity)
        }
        .primaryButtonStyle(backgroundColor: .red, isEnabled: !model.selected.isEmpty)
        .disabled(model.selected.isEmpty)
        .padding(AppTheme.standardPadding)
        .background(.bar)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "checkmark.circle").font(.system(size: 56)).foregroundStyle(.green)
            Text("No duplicates found").font(AppTheme.headingFont)
            Text("Nothing to merge — your photos look unique.")
                .font(AppTheme.captionFont).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Large files (Files app)

@MainActor
final class LargeFilesViewModel: ObservableObject {
    struct FileItem: Identifiable {
        let id: String
        let url: URL
        let size: Int64
        let name: String
    }

    @Published var items: [FileItem] = []
    @Published var selected: Set<String> = []
    @Published var folderName: String?
    @Published var loading = false

    private var folder: URL?
    private var accessing = false

    var selectedSize: Int64 { items.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func scan(_ url: URL) async {
        release()
        accessing = url.startAccessingSecurityScopedResource()
        folder = url
        folderName = url.lastPathComponent
        selected = []
        loading = true

        let found: [FileItem] = await Task.detached(priority: .userInitiated) {
            var result: [FileItem] = []
            let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .nameKey]
            if let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) {
                while let file = e.nextObject() as? URL {
                    let rv = try? file.resourceValues(forKeys: Set(keys))
                    if rv?.isRegularFile == true {
                        result.append(FileItem(id: file.path, url: file,
                                               size: Int64(rv?.fileSize ?? 0),
                                               name: rv?.name ?? file.lastPathComponent))
                    }
                }
            }
            return Array(result.sorted { $0.size > $1.size }.prefix(200))
        }.value

        items = found
        loading = false
    }

    func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    func deleteSelected() async {
        let fm = FileManager.default
        for item in items where selected.contains(item.id) { try? fm.removeItem(at: item.url) }
        selected.removeAll()
        if let folder { await scan(folder) }
    }

    func release() {
        if accessing, let folder { folder.stopAccessingSecurityScopedResource() }
        accessing = false
    }
}

struct LargeFilesView: View {
    @StateObject private var model = LargeFilesViewModel()
    @State private var showPicker = false

    var body: some View {
        Group {
            if model.folderName == nil {
                chooseState
            } else if model.loading {
                ProgressView("Scanning folder…")
            } else {
                fileList
            }
        }
        .navigationTitle("Large files")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { Task { await model.scan(url) } }
        }
        .onDisappear { model.release() }
    }

    private var chooseState: some View {
        VStack(spacing: AppTheme.standardPadding) {
            Image(systemName: "folder.badge.questionmark").font(.system(size: 56)).foregroundStyle(.secondary)
            Text("Find big files").font(AppTheme.headingFont)
            Text("Choose a folder in the Files app (for example iCloud Drive or On My iPhone) and I'll list the largest files so you can delete what you don't need.")
                .font(AppTheme.captionFont).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Choose a folder") { showPicker = true }
                .primaryButtonStyle()
        }
        .padding(AppTheme.largePadding)
    }

    private var fileList: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.folderName ?? "").lineLimit(1)
                Spacer()
                Button("Change") { showPicker = true }.font(AppTheme.captionFont)
            }
            .font(AppTheme.captionFont).foregroundStyle(.secondary)
            .padding(.horizontal).padding(.vertical, 8)

            if model.items.isEmpty {
                Spacer()
                Text("No files found in this folder.").foregroundStyle(.secondary)
                Spacer()
            } else {
                List {
                    ForEach(model.items) { item in
                        HStack(spacing: 12) {
                            Image(systemName: "doc.fill").foregroundStyle(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(AppTheme.captionFont).lineLimit(1)
                                Text(formatBytes(item.size)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: model.selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(model.selected.contains(item.id) ? .blue : .secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { model.toggle(item.id) }
                    }
                }
                .listStyle(.plain)

                Button {
                    Task { await model.deleteSelected() }
                } label: {
                    Text(model.selected.isEmpty
                         ? "Select files to delete"
                         : "Delete \(model.selected.count) · free \(formatBytes(model.selectedSize))")
                    .frame(maxWidth: .infinity)
                }
                .primaryButtonStyle(backgroundColor: .red, isEnabled: !model.selected.isEmpty)
                .disabled(model.selected.isEmpty)
                .padding(AppTheme.standardPadding)
                .background(.bar)
            }
        }
    }
}

// MARK: - Shared

struct PhotosDeniedView: View {
    let message: String
    var body: some View {
        VStack(spacing: AppTheme.standardPadding) {
            Image(systemName: "lock.fill").font(.system(size: 56)).foregroundStyle(.secondary)
            Text("Photos access is off").font(AppTheme.headingFont)
            Text(message)
                .font(AppTheme.captionFont).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .primaryButtonStyle()
        }
        .padding(AppTheme.largePadding)
    }
}
