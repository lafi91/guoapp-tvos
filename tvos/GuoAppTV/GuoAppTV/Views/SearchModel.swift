import Foundation

/// 聚合搜索中单个站源的结果分区。
struct SourceSearchSection: Identifiable, Sendable {
    let id: String
    let name: String
    var items: [Drama]
    var loading: Bool
    var error: String?
}

/// 搜索页的状态与边输入边搜索（原 SearchView 里的逻辑原样搬来）：
/// 停止输入 0.6 秒后用核心的 catalog 关键词搜索，结果按系列归组存进 SeriesLookup，再取联想词。
/// 聚合模式（`source == "all"`）下会并发查询全部 3 个站源并分区实时返回。
/// 输入继续变化时取消上一次，只显示最后一次的结果。
@MainActor
final class SearchModel: ObservableObject {
    @Published private(set) var query = ""
    @Published private(set) var results: [Drama] = []
    /// 聚合搜索时每个站源的独立结果分区。
    @Published private(set) var sections: [SourceSearchSection] = []
    /// 聚合搜索时的站源筛选（`all` 显示全部，否则只看某个站源）。
    @Published var filterSource: String = SourceSite.unifiedID
    /// 当前结果对应的关键词；nil 表示还没搜过（或已清空）。
    @Published private(set) var searchedQuery: String?
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var suggestions: [String] = []
    /// 还没输入时的「大家都在看」：聚合模式下混排 3 个站源热门内容，单站源下取推荐流前 14 部。
    @Published private(set) var popular: [Drama] = []
    @Published private(set) var popularLoading = false
    @Published private(set) var popularError: String?
    /// 在哪个站源里搜（跟随剧场里选的站源；`all` 为三站源聚合搜索）。
    var source = SourceSite.unifiedID

    var isUnified: Bool { source == SourceSite.unifiedID }

    var totalSectionResults: Int {
        sections.reduce(0) { $0 + $1.items.count }
    }

    var visibleSections: [SourceSearchSection] {
        guard filterSource != SourceSite.unifiedID else { return sections }
        return sections.filter { $0.id == filterSource }
    }

    private var task: Task<Void, Never>?
    private var popularTask: Task<Void, Never>?
    private var sectionRetryTasks: [String: Task<Void, Never>] = [:]
    /// 已加载（或正在加载）「大家都在看」的站源；失败后清空，下次进页面自动再试。
    private var popularSource: String?

    /// 输入了关键词、但显示的还不是它的结果（等停止输入或正在搜）。
    var isAwaitingResults: Bool {
        guard let key = LiveSearch.query(from: query) else { return false }
        return loading || searchedQuery != key
    }

    /// 加载「大家都在看」：同一站源只加载一次，force（重试）时重新加载。
    func loadPopular(force: Bool = false) {
        guard force || popularSource != source else { return }
        let source = source
        popularSource = source
        popularTask?.cancel()
        popularLoading = true
        popularError = nil
        popularTask = Task {
            if source == SourceSite.unifiedID {
                let items = await FeedLoader.unifiedPopular(target: SearchCopy.popularCount)
                guard !Task.isCancelled else { return }
                popular = items
                if items.isEmpty { popularSource = nil }
                popularLoading = false
                return
            }
            // 核心存着的推荐够 14 部就直接用（立刻显示，不联网）；推荐页刚开始刷新时存着的可能只有一两部，
            // 那就照常去取。
            let cached = await FeedLoader.cached(source: source)
            if SearchCopy.cachedIsEnough(cached.count) {
                guard !Task.isCancelled else { return }
                popular = Array(cached.prefix(SearchCopy.popularCount))
                popularLoading = false
                return
            }
            do {
                let batch = try await FeedLoader.dramas(source: source, target: SearchCopy.popularCount)
                guard !Task.isCancelled else { return }
                popular = Array(batch.dramas.prefix(SearchCopy.popularCount))
                // 没凑够 14 部（或一部都没有）：下次进页面再试（一部都没有时页面上有提示和重试）。
                if !SearchCopy.cachedIsEnough(popular.count) { popularSource = nil }
            } catch is CancellationError {
                popularSource = nil
            } catch {
                guard !Task.isCancelled else { return }
                popularError = UserFacingError.message(for: error)
                popularSource = nil
            }
            popularLoading = false
        }
    }

    /// 搜索框里的文字变了。
    func update(text: String) {
        guard text != query else { return }
        query = text
        task?.cancel()
        task = Task { await liveSearch(text) }
    }

    /// 遥控器点搜索或语音听写提交：不等防抖，立刻搜。
    func submit(text: String) {
        query = text
        guard let key = LiveSearch.query(from: text) else {
            clearResults()
            return
        }
        task?.cancel()
        cancelSectionRetries()
        task = Task { await searchImmediately(key) }
    }

    /// 切换站源：若当前已有关键词，在新站源重新搜一次。
    func switchSource(to newSource: String) {
        let changed = source != newSource
        source = newSource
        loadPopular()
        if changed, let key = LiveSearch.query(from: query) {
            searchedQuery = nil
            filterSource = SourceSite.unifiedID
            task?.cancel()
            cancelSectionRetries()
            task = Task { await searchImmediately(key) }
        }
    }

    func retry() {
        guard let key = LiveSearch.query(from: query) else { return }
        task?.cancel()
        cancelSectionRetries()
        task = Task { await search(key) }
    }

    /// 聚合搜索下单独重试某个失败的站源。
    func retrySection(_ sourceID: String) {
        guard isUnified,
              let key = LiveSearch.query(from: query),
              let index = sections.firstIndex(where: { $0.id == sourceID })
        else { return }
        sectionRetryTasks[sourceID]?.cancel()
        sections[index].loading = true
        sections[index].error = nil
        sectionRetryTasks[sourceID] = Task {
            do {
                let result = try await CoreClient.shared.catalog(source: sourceID, query: key, session: "search-\(sourceID)")
                guard !Task.isCancelled, LiveSearch.query(from: self.query) == key else { return }
                if let current = sections.firstIndex(where: { $0.id == sourceID }) {
                    sections[current].items = result.items
                    sections[current].loading = false
                    sections[current].error = nil
                }
                results = sections.flatMap(\.items)
                await rememberSeries(result.items)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, LiveSearch.query(from: self.query) == key else { return }
                if let current = sections.firstIndex(where: { $0.id == sourceID }) {
                    sections[current].loading = false
                    sections[current].error = UserFacingError.message(for: error)
                }
            }
        }
    }

    private func clearResults() {
        task?.cancel()
        cancelSectionRetries()
        suggestions = []
        results = []
        sections = []
        filterSource = SourceSite.unifiedID
        searchedQuery = nil
        error = nil
        loading = false
    }

    private func cancelSectionRetries() {
        for task in sectionRetryTasks.values { task.cancel() }
        sectionRetryTasks.removeAll()
    }

    private func searchImmediately(_ key: String) async {
        await search(key)
        guard !Task.isCancelled else { return }
        let words = (try? await CoreClient.shared.suggestions(query: key)) ?? []
        guard !Task.isCancelled else { return }
        suggestions = words.filter { $0 != key }
    }

    private func liveSearch(_ text: String) async {
        guard let key = LiveSearch.query(from: text) else {
            clearResults()
            return
        }
        try? await Task.sleep(for: LiveSearch.debounce)
        guard !Task.isCancelled else { return }
        if key != searchedQuery {
            await search(key)
        } else {
            // 改回了正在显示的关键词（输入后又删掉）：不重搜；被取消的上一次可能留下了加载中状态。
            loading = false
        }
        guard !Task.isCancelled else { return }
        let words = (try? await CoreClient.shared.suggestions(query: key)) ?? []
        guard !Task.isCancelled else { return }
        suggestions = words.filter { $0 != key }
    }

    // MARK: - 搜索（聚合模式下三站源并发独立会话）

    private func search(_ key: String) async {
        cancelSectionRetries()
        loading = true
        error = nil
        if isUnified {
            await searchUnified(key)
            return
        }
        sections = []
        do {
            let result = try await CoreClient.shared.catalog(source: source, query: key, session: "search")
            // 输入已经变了：这次的结果作废（新的一次会自己更新状态）。
            guard !Task.isCancelled else { return }
            results = result.items
            searchedQuery = key
            await rememberSeries(result.items)
        } catch is CancellationError {
            // 被更新的关键词取代（核心取消了这次）：新的那次会自己更新状态。
            return
        } catch {
            guard !Task.isCancelled else { return }
            self.error = UserFacingError.message(for: error)
            searchedQuery = key
        }
        loading = false
    }

    private func searchUnified(_ key: String) async {
        let sites = SourceSite.concreteSources(allSources: true)
        searchedQuery = key
        filterSource = SourceSite.unifiedID
        results = []
        sections = sites.map { SourceSearchSection(id: $0.id, name: $0.name, items: [], loading: true, error: nil) }

        await withTaskGroup(of: (String, [Drama]?, String?, Bool).self) { group in
            for site in sites {
                group.addTask {
                    do {
                        // 每个站源独立 session，避免核心 beginRead 取消兄弟站源的并发搜索。
                        let result = try await CoreClient.shared.catalog(source: site.id, query: key, session: "search-\(site.id)")
                        return (site.id, result.items, nil, false)
                    } catch is CancellationError {
                        return (site.id, nil, nil, true)
                    } catch {
                        return (site.id, nil, UserFacingError.message(for: error), false)
                    }
                }
            }
            for await (siteID, items, err, cancelled) in group {
                guard !Task.isCancelled else { return }
                if cancelled { continue }
                if let index = sections.firstIndex(where: { $0.id == siteID }) {
                    sections[index].loading = false
                    if let items {
                        sections[index].items = items
                        sections[index].error = nil
                    } else {
                        sections[index].error = err
                    }
                }
                results = sections.flatMap(\.items)
                if let items {
                    await rememberSeries(items)
                }
            }
        }
        guard !Task.isCancelled else { return }
        loading = false
        if results.isEmpty && sections.allSatisfy({ $0.error != nil }) {
            self.error = sections.compactMap(\.error).first
        }
    }

    private func rememberSeries(_ items: [Drama]) async {
        // 归组出的系列存进 SeriesLookup，进详情页时「本系列」直接命中、不再搜索。
        for case .series(let group) in SeriesGrouping.group(items, title: \.title, source: \.source) {
            await SeriesLookup.shared.remember(group)
        }
    }
}
