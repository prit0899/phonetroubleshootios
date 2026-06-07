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

// MARK: - Device storage / cache helpers

enum DeviceStorage {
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

// MARK: - Clean Up screen

struct CleanUpView: View {
    @State private var storage: (used: Int64, free: Int64, total: Int64)?
    @State private var cacheSize: Int64 = 0
    @State private var isClearing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppTheme.largePadding) {
                    storageCard
                    cacheCard
                    photoSection
                }
                .padding(AppTheme.standardPadding)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Clean Up")
            .task { refresh() }
        }
    }

    private func refresh() {
        storage = DeviceStorage.usage()
        cacheSize = AppCache.currentSize()
    }

    // MARK: Storage gauge

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            Text("iPhone Storage")
                .font(AppTheme.headingFont)

            if let storage {
                let usedFraction = storage.total > 0 ? Double(storage.used) / Double(storage.total) : 0
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(.systemGray5)).frame(height: 18)
                        Capsule()
                            .fill(usedFraction > 0.9 ? Color.red : .blue)
                            .frame(width: max(8, geo.size.width * usedFraction), height: 18)
                    }
                }
                .frame(height: 18)

                HStack {
                    Label(formatBytes(storage.free) + " free", systemImage: "circle.fill")
                        .foregroundStyle(.blue)
                    Spacer()
                    Text(formatBytes(storage.used) + " of " + formatBytes(storage.total) + " used")
                        .foregroundStyle(.secondary)
                }
                .font(AppTheme.captionFont)
            } else {
                Text("Storage information is unavailable.")
                    .font(AppTheme.captionFont)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // MARK: Cache

    private var cacheCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            HStack {
                Image(systemName: "trash.circle.fill")
                    .font(.title)
                    .foregroundStyle(.blue)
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
                    storage = DeviceStorage.usage()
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

            NavigationLink {
                PhotoCleanupView(category: .largeVideos)
            } label: {
                photoRow(icon: "video.fill", title: "Large videos",
                         subtitle: "Videos are usually the biggest space users")
            }

            NavigationLink {
                PhotoCleanupView(category: .screenshots)
            } label: {
                photoRow(icon: "camera.viewfinder", title: "Screenshots",
                         subtitle: "Screen pictures that pile up over time")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func photoRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(.blue).frame(width: 36)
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

nonisolated enum PhotoCategory {
    case largeVideos, screenshots

    var title: String {
        switch self {
        case .largeVideos: return "Large videos"
        case .screenshots: return "Screenshots"
        }
    }

    func fetch() -> PHFetchResult<PHAsset> {
        switch self {
        case .largeVideos:
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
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
