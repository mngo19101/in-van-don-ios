import Foundation

/// Preparation can only obtain URLs. Opening even a single report can mark it printed.
@MainActor
final class PrintLinks {
    typealias Issue = @MainActor (Draft) async throws -> URL
    static let limit = 24
    private struct Entry {
        let draft: Draft
        let url: URL
        let until: TimeInterval
    }
    private let issue: Issue
    private let now: () -> TimeInterval
    private var cache = [String:Entry]()
    private var queue = [Draft]()
    private var warm: Task<Void,Never>?
    private var warming: Draft?
    private var issuing: Task<URL,Error>?
    private var expiry: Task<Void,Never>?
    private var generation = 0
    private var retryWarmAfter: TimeInterval = 0
    var preparing: Bool { warm != nil }

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         issue: @escaping Issue) {
        self.now = now
        self.issue = issue
    }

    private func prune() {
        let t = now()
        cache = cache.filter { $0.value.until > t }
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        guard let first = cache.values.map(\.until).min() else { return }
        let delay = max(0.1,first-now())
        expiry = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds:UInt64(delay*1_000_000_000)) } catch { return }
            self?.prune()
            self?.scheduleExpiry()
        }
    }

    func clear() {
        generation += 1
        warm?.cancel()
        expiry?.cancel()
        warm = nil
        warming = nil
        expiry = nil
        queue.removeAll()
        cache.removeAll()
        retryWarmAfter = 0
    }

    /// Keep authenticated calls serial, including session renewal. Downloads are independent.
    private func fresh(_ draft: Draft) async throws -> URL {
        while let prior = issuing {
            _ = await prior.result
            try Task.checkCancellation()
        }
        try Task.checkCancellation()
        let request = Task { @MainActor in
            defer { self.issuing = nil }
            try Task.checkCancellation()
            return try await self.issue(draft)
        }
        issuing = request
        return try await withTaskCancellationHandler(operation: {
            try await request.value
        }, onCancel: { request.cancel() })
    }

    func prepare(_ drafts: [Draft]) {
        prune()
        var seen = Set<String>()
        queue = drafts.prefix(Self.limit).filter {
            seen.insert($0.id).inserted && cache[$0.id]?.draft != $0 && $0 != warming
        }
        start()
    }

    private func start() {
        guard warm == nil, !queue.isEmpty, now() >= retryWarmAfter else { return }
        let draft = queue.removeFirst()
        warming = draft
        let epoch = generation
        warm = Task { @MainActor [weak self] in
            guard let self else { return }
            let url = try? await self.fresh(draft)
            guard epoch == self.generation else { return }
            self.warming = nil
            self.warm = nil
            if !Task.isCancelled {
                if let url {
                    self.prune()
                    if self.cache.count >= Self.limit,
                       let oldest = self.cache.min(by:{ $0.value.until < $1.value.until }) {
                        self.cache.removeValue(forKey:oldest.key)
                    }
                    self.cache[draft.id] = Entry(draft:draft,url:url,until:self.now()+600)
                    self.scheduleExpiry()
                } else {
                    self.retryWarmAfter = self.now()+20
                    self.queue.removeAll()
                }
            }
            self.start()
        }
    }

    func prioritize(_ orders: [Draft]) {
        queue.removeAll()
        if let draft = warming, !orders.prefix(2).contains(draft) { warm?.cancel() }
    }

    func take(_ draft: Draft) async throws -> URL {
        try Task.checkCancellation()
        if warming == draft { await warm?.value }
        try Task.checkCancellation()
        if let entry = cache.removeValue(forKey:draft.id), entry.draft == draft, entry.until > now() {
            return entry.url
        }
        return try await fresh(draft)
    }
}

/// Exists only during one explicit Print or Export action. At most one selected
/// order can be open ahead of the order that is being sent to the printer.
@MainActor
final class A7PrintBatch {
    typealias Load = @MainActor (Draft, URL) async throws -> Data
    private let orders: [Draft]
    private let links: PrintLinks
    private let load: Load
    private var jobs = [Int:Task<Data,Error>]()
    private var index = 0
    private var stopped = false

    init(orders: [Draft], links: PrintLinks, load: @escaping Load) {
        self.orders = orders
        self.links = links
        self.load = load
    }

    func cancel() {
        stopped = true
        for job in jobs.values { job.cancel() }
        jobs.removeAll()
    }

    private func start(_ i: Int) {
        guard i < orders.count, jobs[i] == nil else { return }
        let draft = orders[i]
        jobs[i] = Task(priority:.userInitiated) { @MainActor [links,load] in
            for attempt in 0...1 {
                let url = try await links.take(draft)
                try Task.checkCancellation()
                do { return try await load(draft,url) }
                catch is ViettelPost.ExpiredLink where attempt == 0 { continue }
                catch is ViettelPost.ExpiredLink { break }
            }
            throw Notice("Liên kết A7 đã hết hạn. Hãy tải lại đơn rồi bấm In.")
        }
    }

    func next(for draft: Draft) async throws -> Data {
        guard !stopped, index < orders.count, orders[index] == draft else { throw CancellationError() }
        if index == 0 { links.prioritize(orders) }
        start(index)
        start(index+1)
        guard let current = jobs[index] else { throw CancellationError() }
        do {
            let data = try await current.value
            guard !stopped else { throw CancellationError() }
            jobs.removeValue(forKey:index)
            index += 1
            return data
        } catch {
            cancel()
            throw error
        }
    }
}
