import Foundation

/// One fetch at a time for the account. Only validated PDFs are kept, never print commands.
@MainActor
final class LabelBuffer {
    typealias Fetch = @MainActor (Draft) async throws -> Data
    private let fetch: Fetch
    private let now: () -> TimeInterval
    private struct Entry {
        let order: Draft
        let pdf: Data
        let expiry: TimeInterval
    }
    private var cache = [String:Entry]()
    private var queue = [Draft]()
    private var active: Draft?
    private var worker: Task<Void,Never>?
    private var expiry: Task<Void,Never>?
    private var generation = 0
    private var nextWarm: TimeInterval = 0
    private var failed = [String:TimeInterval]()
    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         fetch: @escaping Fetch) {
        self.now = now
        self.fetch = fetch
    }
    private func prune() {
        let t = now()
        cache = cache.filter { $0.value.expiry > t }
        failed = failed.filter { $0.value > t }
    }
    private func scheduleExpiry() {
        expiry?.cancel()
        guard let first = cache.values.map(\.expiry).min() else { return }
        let delay = max(0.1,first-now())
        expiry = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds:UInt64(delay*1_000_000_000)) } catch { return }
            self?.prune()
            self?.scheduleExpiry()
        }
    }
    func clear() {
        generation += 1
        worker?.cancel()
        expiry?.cancel()
        worker = nil; expiry = nil; active = nil
        cache.removeAll()
        failed.removeAll()
        queue.removeAll()
        nextWarm = 0
    }
    func prepare(_ drafts: [Draft]) {
        prune()
        var seen = Set<String>()
        queue = drafts.prefix(12).filter {
            seen.insert($0.id).inserted && cache[$0.id]?.order != $0 && failed[$0.id] == nil && $0 != active
        }
        start()
    }
    private func start() {
        guard active == nil, !queue.isEmpty, now() >= nextWarm else { return }
        let draft = queue.removeFirst()
        active = draft
        let epoch = generation
        worker = Task { @MainActor [weak self,fetch] in
            let pdf: Data?
            if Task.isCancelled { pdf = nil } else { pdf = try? await fetch(draft) }
            guard let self, epoch == self.generation else { return }
            self.active = nil
            self.worker = nil
            if !Task.isCancelled {
                if let pdf, pdf.count <= 8_000_000 {
                    self.prune()
                    self.cache[draft.id] = Entry(order:draft,pdf:pdf,expiry:self.now()+60)
                    while self.cache.count > 12 || self.cache.values.reduce(0,{ $0+$1.pdf.count }) > 16_000_000 {
                        guard let oldest = self.cache.min(by:{ $0.value.expiry < $1.value.expiry }) else { break }
                        self.cache.removeValue(forKey:oldest.key)
                    }
                    self.scheduleExpiry()
                    self.start()
                } else {
                    // Do not keep hitting a failing endpoint. A deliberate tap can retry.
                    self.failed[draft.id] = self.now()+30
                    self.nextWarm = self.now()+15
                    self.queue.removeAll()
                }
            } else { self.start() }
        }
    }
    func pause() {
        queue.removeAll()
        worker?.cancel()
    }
    func take(_ draft: Draft) async throws -> Data {
        queue.removeAll()
        if active != draft { worker?.cancel() }
        if cache[draft.id]?.order != draft || (cache[draft.id]?.expiry ?? 0) <= now() {
            await worker?.value
        }
        prune()
        if let entry = cache.removeValue(forKey:draft.id), entry.order == draft { return entry.pdf }
        return try await fetch(draft)
    }
}
