import AppKit
import Combine
import Vision
import ImageIO

/// Builds a searchable text index on this Mac. No image or text leaves the process.
final class OCRIndexer: ObservableObject {
    static let shared = OCRIndexer()
    @Published private(set) var texts: [String: String] = [:]
    private var pending: Set<String> = []
    private var active: Set<String> = []
    private var observation: AnyCancellable?
    private let worker = DispatchQueue(label: "com.pastey.ocr", qos: .utility)
    private let url = StorageManager.shared.fileURL.deletingLastPathComponent().appendingPathComponent("ocr_index.json")

    private init() {
        if let data = try? Data(contentsOf: url), let index = try? JSONDecoder().decode([String: String].self, from: data) { texts = index }
    }
    func start() {
        guard observation == nil else { return }
        observation = StorageManager.shared.$items.sink { [weak self] items in self?.index(items) }
    }
    func text(for item: PasteyItem) -> String { texts[item.checksum] ?? "" }
    private func index(_ items: [PasteyItem]) {
        let images = items.filter { $0.rawType == .image }
        active = Set(images.map(\.checksum))
        let cleaned = texts.filter { active.contains($0.key) }
        if cleaned.count != texts.count { texts = cleaned; persist() }
        for item in images where texts[item.checksum] == nil && !pending.contains(item.checksum) {
            guard let data = item.imageData else { continue }
            let checksum = item.checksum
            pending.insert(checksum)
            worker.async { [weak self] in
                let recognized = Self.recognizeText(in: data)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.pending.remove(checksum)
                    guard self.active.contains(checksum) else { return }
                    self.texts[checksum] = recognized
                    self.persist()
                }
            }
        }
    }
    /// Pure on-device recognition; it does not initialize the shared index or read history.
    static func recognizeText(in data: Data) -> String {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return "" }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            do {
                try VNImageRequestHandler(cgImage: image).perform([request])
                return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            } catch { return "" }
        }
    }
    private func persist() {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(texts).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { QuickPasteManager.shared.notice = "Image text search works this session; its local index couldn’t be saved." }
    }
}
