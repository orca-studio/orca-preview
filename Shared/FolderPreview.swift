import SwiftUI

extension FolderUsage {
    var itemCounts: String {
        let fileCount = String(localized: "\(files) files")
        let folderCount = String(localized: "\(folders) subfolders")
        return fileCount + " · " + folderCount
    }
}

/// A non-interactive summary of this folder, including nested contents.
struct FolderPreview: View {
    let url: URL
    @State private var usage: FolderUsage?
    @State private var scanning = true
    @State private var failed = false
    private let colors: [Color] = [.blue, .green, .indigo, .orange, .pink]

    init(url: URL, snapshot: FolderUsage? = nil) {
        self.url = url
        _usage = State(initialValue: snapshot)
        _scanning = State(initialValue: snapshot == nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 8) {
                Image(systemName: "internaldrive").foregroundStyle(.secondary)
                Text("Disk Usage").font(.headline)
                Spacer()
                if scanning {
                    ProgressView().controlSize(.small)
                    Text("Calculating…").foregroundStyle(.secondary)
                }
            }
            if failed {
                Text("Can’t read this folder. Check its permissions.").foregroundStyle(.secondary)
            } else if let usage {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(size(usage.allocated))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit().minimumScaleFactor(0.65).lineLimit(1)
                    Spacer(minLength: 0)
                    Text(usage.itemCounts)
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                bar(usage)
                if usage.files + usage.folders == 0 && !scanning && usage.skipped == 0 {
                    Text("Empty Folder").foregroundStyle(.secondary)
                }
                VStack(spacing: 0) {
                    ForEach(usage.largest.indices, id: \.self) { i in
                        let entry = usage.largest[i]
                        row(entry.name, icon: entry.directory ? "folder.fill" : "doc.fill",
                            color: colors[i], bytes: entry.bytes, total: usage.allocated)
                    }
                    if usage.remaining > 0 {
                        row(String(localized: "Other"), icon: "ellipsis", color: .secondary,
                            bytes: usage.remaining, total: usage.allocated)
                    }
                }
                Divider()
                HStack {
                    Text(String(localized: "Total file size \(size(usage.logical))"))
                    Spacer()
                    if usage.skipped > 0 {
                        Text(String(localized: "Partial results · \(usage.skipped) items skipped")).foregroundStyle(.orange)
                    } else {
                        Text("Includes hidden files · Skips symbolic links")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 30).padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: url) {
            guard scanning else { return }
            do {
                let result = try await FolderUsage.scan(url) { partial in
                    if !Task.isCancelled { usage = partial }
                }
                try Task.checkCancellation()
                usage = result
                scanning = false
            } catch {
                if !Task.isCancelled { failed = true; scanning = false }
            }
        }
    }

    private func size(_ bytes: Int64) -> String {
        bytes == 0 ? "0 B" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func bar(_ usage: FolderUsage) -> some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(usage.largest.indices, id: \.self) { index in
                    colors[index].frame(width: geometry.size.width *
                        CGFloat(usage.largest[index].bytes) / CGFloat(max(1, usage.allocated)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.2))
            .clipShape(Capsule())
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }

    private func row(_ name: String, icon: String, color: Color, bytes: Int64, total: Int64) -> some View {
        let percent = Double(bytes) * 100 / Double(max(total, 1))
        return HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 18)
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Text(percent > 0 && percent < 0.1 ? "<0.1%" : String(format: "%.1f%%", percent))
                .foregroundStyle(.secondary).monospacedDigit()
            Text(size(bytes)).monospacedDigit().frame(width: 100, alignment: .trailing)
        }
        .frame(height: 35)
    }
}
