import AppKit
import LinkPresentation
import Combine

/// Optional direct website metadata fetching; disabled unless the user enables it.
final class LinkPreviewStore: ObservableObject {
    static let shared = LinkPreviewStore()
    struct Preview { var title: String?; var image: NSImage? }
    @Published private(set) var previews: [String: Preview] = [:]
    private var providers: [String: LPMetadataProvider] = [:]
    private var attempted: Set<String> = []
    func request(_ value: String) {
        guard UserDefaults.standard.bool(forKey: "pastey.linkPreviews"),
              !attempted.contains(value), let url = URL(string: value),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.user == nil, url.password == nil else { return }
        attempted.insert(value)
        let provider = LPMetadataProvider()
        provider.timeout = 8
        providers[value] = provider
        provider.startFetchingMetadata(for: url) { [weak self] metadata, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                guard UserDefaults.standard.bool(forKey: "pastey.linkPreviews") else { self.providers.removeValue(forKey: value); return }
                self.previews[value] = Preview(title: metadata?.title, image: nil)
                self.providers.removeValue(forKey: value)
                metadata?.imageProvider?.loadObject(ofClass: NSImage.self) { [weak self] object, _ in
                    guard let image = object as? NSImage else { return }
                    DispatchQueue.main.async { [weak self] in
                        guard UserDefaults.standard.bool(forKey: "pastey.linkPreviews") else { return }
                        self?.previews[value]?.image = image
                    }
                }
            }
        }
    }
    func reset() {
        for provider in providers.values { provider.cancel() }
        providers = [:]; attempted = []; previews = [:]
        NotificationCenter.default.post(name: .init("pastey.linkPreviewsChanged"), object: nil)
    }
}
