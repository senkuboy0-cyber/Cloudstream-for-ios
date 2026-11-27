import SwiftUI
import Shared

/// Port of DownloadFragment (simplified for iOS): lists files downloaded to
/// Documents/CloudStream/Downloads and plays them with the in-app player.
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    @Published var downloads: [DownloadItem] = []
    @Published var activeDownloads: [String: Double] = [:] // url -> progress

    struct DownloadItem: Identifiable {
        let url: URL
        let name: String
        let sizeBytes: Int64
        let id: String { name }
    }

    var downloadsDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = documents.appendingPathComponent("CloudStream/Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {}

    func reload() {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: downloadsDirectory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        downloads = items
            .filter { !$0.hasDirectoryPath }
            .map { url in
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return DownloadItem(url: url, name: url.lastPathComponent, sizeBytes: Int64(size))
            }
            .sorted { $0.name < $1.name }
    }

    /// Downloads a stream link to the Downloads folder with progress updates.
    func download(urlString: String, suggestedName: String, headers: [String: String] = [:]) {
        guard let url = URL(string: urlString) else { return }
        let safeName = suggestedName
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        let fileName = safeName.hasSuffix(".mp4") || safeName.hasSuffix(".mkv")
            ? safeName
            : safeName + ".mp4"
        let destination = downloadsDirectory.appendingPathComponent(fileName)

        activeDownloads[urlString] = 0

        var request = URLRequest(url: url)
        headers.forEach { key, value in
            request.setValue(value, forHTTPHeaderField: key)
        }

        let task = URLSession.shared.downloadTask(with: request) { [weak self] tempUrl, _, error in
            DispatchQueue.main.async {
                self?.activeDownloads.removeValue(forKey: urlString)
                if let tempUrl, error == nil {
                    try? FileManager.default.removeItem(at: destination)
                    try? FileManager.default.moveItem(at: tempUrl, to: destination)
                    self?.reload()
                }
            }
        }

        // Observe progress.
        progressObservation(urlString: urlString, task: task)
        task.resume()
    }

    private func progressObservation(urlString: String, task: URLSessionDownloadTask) {
        // Lightweight polling of countOfBytesReceived.
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            if task.state == .completed || task.state == .canceling {
                timer.invalidate()
                return
            }
            let expected = task.countOfBytesExpectedToReceive
            let received = task.countOfBytesReceived
            if expected > 0 {
                self.activeDownloads[urlString] = Double(received) / Double(expected)
            }
        }
    }

    func delete(_ item: DownloadItem) {
        try? FileManager.default.removeItem(at: item.url)
        reload()
    }
}

struct DownloadsView: View {
    @EnvironmentObject var theme: ThemeManager
    @StateObject private var manager = DownloadManager.shared
    @State private var playingUrl: URL?

    var body: some View {
        NavigationView {
            Group {
                if manager.downloads.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 36))
                            .foregroundColor(theme.scheme.grayTextColor)
                        Text("No downloads yet")
                            .font(.system(size: 14))
                            .foregroundColor(theme.scheme.grayTextColor)
                        Text("Download streams from the player menu")
                            .font(.system(size: 12))
                            .foregroundColor(theme.scheme.grayTextColor)
                    }
                } else {
                    List {
                        ForEach(manager.downloads) { item in
                            Button {
                                playingUrl = item.url
                            } label: {
                                HStack {
                                    Image(systemName: "play.circle.fill")
                                        .font(.system(size: 24))
                                        .foregroundColor(theme.scheme.accent)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name)
                                            .font(.system(size: 14))
                                            .foregroundColor(theme.scheme.textColor)
                                            .lineLimit(1)
                                        Text(ByteCountFormatter.string(fromByteCount: item.sizeBytes, countStyle: .file))
                                            .font(.system(size: 11))
                                            .foregroundColor(theme.scheme.grayTextColor)
                                    }
                                    Spacer()
                                }
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                manager.delete(manager.downloads[index])
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .background(theme.scheme.blackBackground)
                }
            }
            .cloudStreamBackground(theme.scheme)
            .navigationTitle("Downloads")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
        .onAppear {
            manager.reload()
        }
        .fullScreenCover(item: $playingUrl) { url in
            PlayerView(config: PlayerConfig.direct(url: url, title: url.lastPathComponent))
        }
    }
}

extension URL: Identifiable {
    public var id: String { absoluteString }
}
