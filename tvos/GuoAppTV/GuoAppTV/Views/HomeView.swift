import SwiftUI

/// 首页：内容发现页。
///
/// 结构：目录浏览 —— 站源、分类、榜单筛选 + 海报网格（保留原有全部分类、
/// 无限滚动与榜单能力，切换分类时自动回到目录顶部）。
struct HomeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var store: Store
    @StateObject private var launcher = PlaybackLauncher()
    @State private var categories: [Category] = [.all]
    @State private var selectedCategory = ""
    @State private var items: [Drama] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var warning = ""
    @State private var loading = false
    /// 正在加载第一页的次数（换分类 / 榜单 / 站源）：大于 0 时网格变暗、分类行下转圈，不清空网格。
    @State private var firstPageLoads = 0
    /// 正在显示上次存下的内容（榜单快照或核心缓存的片库），新的在后台加载：不变暗、不转圈。
    @State private var showingSaved = false
    /// 加载领号（LoadGeneration）：只有最新一次加载的结果能改界面。
    @State private var loads = LoadGeneration()
    @State private var error: String?
    @State private var categoriesSource = ""
    @State private var rankingBoards: [RankingBoard] = []
    @State private var selectedBoard = ""
    @State private var rankingBoardsSource = ""
    @State private var didApplyDefaultRanking = false
    @State private var path: [Drama] = []
    /// 一站式聚合首页（`selectedSource == "all"`）的各个横向货架状态。
    @State private var hubShelves: [HubShelf] = Self.defaultHubShelves
    @State private var hubLoads = LoadGeneration()
    @State private var hubLoadedOnce = false
    /// 是否已应用过「红果默认展开榜单」：只应用一次，避免覆盖用户之后
    /// 手动点的分类或「全部」；视图存活期间选择一直保留。

    /// 榜单模式的哨兵分类 id：与核心分类 id 不冲突。
    private static let rankingCategoryId = "__ranking__"
    private var isRankingMode: Bool { selectedCategory == Self.rankingCategoryId }
    private var isUnifiedMode: Bool { appState.selectedSource == SourceSite.unifiedID }

    private var loadKey: String { appState.selectedSource + "|" + selectedCategory + "|" + selectedBoard }

    private struct HubShelf: Identifiable {
        let id: String
        let title: String
        let source: String
        let category: String
        let board: String?
        let showRank: Bool
        var items: [Drama] = []
        var loading = false
        var error: String? = nil
    }

    private static let defaultHubShelves: [HubShelf] = [
        HubShelf(id: "hongguo-hot", title: "红果 · 热播榜", source: "hongguo", category: "", board: "hongguo-hot", showRank: true),
        HubShelf(id: "ikanbot-movie", title: "爱看机器人 · 热门电影", source: "ikanbot", category: "movie-热门", board: nil, showRank: false),
        HubShelf(id: "ikanbot-tv", title: "爱看机器人 · 热门剧集", source: "ikanbot", category: "tv-热门", board: nil, showRank: false),
        HubShelf(id: "hanxiaoquan-latest", title: "韩小圈 · 最新韩剧", source: "hanxiaoquan", category: "1", board: nil, showRank: false),
    ]

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: TVTheme.sectionSpacing) {
                        catalogSection
                    }
                    .padding(.horizontal, TVTheme.posterPageInset)
                    .padding(.top, 0)
                    .padding(.bottom, 56)
                }
                .onChange(of: loadKey) { _ in
                    // 切换站源 / 分类 / 榜单后回到目录区。
                    DispatchQueue.main.async {
                        proxy.scrollTo("catalog-top", anchor: .top)
                    }
                }
            }
            .navigationDestination(for: Drama.self) { drama in
                DetailView(drama: drama)
            }
            .navigationDestination(for: ProducerRoute.self) { route in
                ProducerView(drama: route.drama)
            }
            .playbackLauncher(launcher)
            .onAppear {
                // 首次进入首页且为红果站源时，默认展开榜单，不用每次手动点。
                if !didApplyDefaultRanking, appState.selectedSource == "hongguo" {
                    didApplyDefaultRanking = true
                    selectedCategory = Self.rankingCategoryId
                }
            }
            .task(id: loadKey) {
                if isUnifiedMode {
                    await loadUnifiedHub(force: !hubLoadedOnce)
                } else {
                    await reload(firstPage: true)
                }
            }
        }
    }

    // MARK: - 目录浏览区

    private var catalogSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if appState.allSources {
                sourceRow
            }
            if isUnifiedMode {
                unifiedHubContent
                    .padding(.top, 12)
            } else {
                categoryRow
                    .overlay(alignment: .bottomLeading) {
                        if isSwitching {
                            ProgressView()
                                .padding(.leading, 12)
                                .offset(y: 56)
                        }
                    }
                if !warning.isEmpty {
                    Text(warning)
                        .font(.system(size: TVTheme.TextSize.caption2))
                        .foregroundColor(TVTheme.textTertiary)
                }
                // 海报区往下挪：单独给海报加顶部间距，只动海报、不动上面那行。
                catalogContent
                    .padding(.top, 12)
            }
        }
        .id("catalog-top")
    }

    // MARK: - 一站式聚合首页（Apple TV App 风格横向货架）

    private var unifiedHubContent: some View {
        VStack(alignment: .leading, spacing: 36) {
            continueWatchingShelf
            ForEach(hubShelves) { shelf in
                hubShelfView(shelf)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var continueWatchingShelf: some View {
        let history = SeriesGrouping.newestPartPerSeries(
            store.recentHistory, title: \.drama.title, source: \.drama.source
        )
        if !history.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text("继续观看")
                        .font(.system(size: TVTheme.TextSize.headline, weight: .bold))
                        .foregroundColor(TVTheme.textPrimary)
                    Text("跨站源续播 · 按播放键直接继续")
                        .font(.system(size: TVTheme.TextSize.caption))
                        .foregroundColor(TVTheme.textTertiary)
                }
                .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 32) {
                        ForEach(history, id: \.item.drama.id) { collapsed in
                            let entry = collapsed.item
                            Button {
                                launcher.play(entry.drama, store: store)
                            } label: {
                                ContinueWatchingCard(
                                    progress: entry,
                                    isLoading: launcher.loadingDramaID == entry.drama.id,
                                    seriesTitle: collapsed.seriesTitle,
                                    partLabel: collapsed.partLabel,
                                    updateBadge: store.updateBadge(for: entry.drama.id)
                                )
                            }
                            .buttonStyle(ContinueCardButtonStyle())
                            .onPlayPauseCommand { launcher.play(entry.drama, store: store) }
                            .contextMenu {
                                Button {
                                    path.append(entry.drama)
                                } label: {
                                    Label("查看详情", systemImage: "info.circle")
                                }
                                Button(role: .destructive) {
                                    store.deleteHistory(for: entry.drama)
                                } label: {
                                    Label("从观看记录中移除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 24)
                }
            }
        }
    }

    private func hubShelfView(_ shelf: HubShelf) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 16) {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(TVTheme.sourceColor(for: shelf.source))
                        .frame(width: 6, height: 32)
                    Text(shelf.title)
                        .font(.system(size: TVTheme.TextSize.headline, weight: .bold))
                        .foregroundColor(TVTheme.textPrimary)
                }
                if shelf.loading && !shelf.items.isEmpty {
                    ProgressView()
                }
                Spacer()
                TVChip(title: "查看全部 ›", compact: true) {
                    selectedCategory = shelf.source == "hongguo" ? Self.rankingCategoryId : ""
                    appState.selectedSource = shelf.source
                }
            }
            .padding(.horizontal, 16)

            if shelf.items.isEmpty && shelf.loading {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 28) {
                        ForEach(0..<6, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 12) {
                                RoundedRectangle(cornerRadius: TVTheme.posterRadius, style: .continuous)
                                    .fill(TVTheme.surface)
                                    .frame(width: 220, height: 330)
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(TVTheme.surface)
                                    .frame(width: 160, height: 24)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 24)
                }
            } else if shelf.items.isEmpty, let error = shelf.error {
                HStack(spacing: 24) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 28))
                        .foregroundColor(TVTheme.textSecondary)
                    Text(error)
                        .font(.system(size: TVTheme.TextSize.caption))
                        .foregroundColor(TVTheme.textSecondary)
                        .lineLimit(2)
                    Spacer()
                    TVChip(title: "重试", compact: true) {
                        Task { await reloadHubShelf(shelf.id) }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(TVTheme.surfaceDim)
                )
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            } else if shelf.items.isEmpty {
                Text("暂无内容")
                    .font(.system(size: TVTheme.TextSize.caption))
                    .foregroundColor(TVTheme.textTertiary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 28)
            } else {
                let preview = Array(shelf.items.prefix(16))
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 28) {
                        ForEach(Array(preview.enumerated()), id: \.element.id) { index, drama in
                            TVPosterCard(
                                drama: drama,
                                rank: shelf.showRank ? index + 1 : nil,
                                sourceTag: SourceSite.shortName(for: drama.source),
                                sourceTagColor: TVTheme.sourceColor(for: drama.source),
                                isLoading: launcher.loadingDramaID == drama.id
                            )
                            .frame(width: 220)
                            .onPlayPauseCommand { launcher.play(drama, store: store) }
                        }
                    }
                    .prefetchesOnPosterFocus(preview)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 24)
                }
            }
        }
    }

    private func loadUnifiedHub(force: Bool) async {
        if !force, hubLoadedOnce, hubShelves.contains(where: { !$0.items.isEmpty }) {
            return
        }
        let generation = hubLoads.begin()
        hubLoadedOnce = true
        for index in hubShelves.indices {
            hubShelves[index].loading = true
            hubShelves[index].error = nil
            if let board = hubShelves[index].board,
               hubShelves[index].items.isEmpty,
               let saved = RankingSnapshotStore.shared.snapshot(board: board) {
                hubShelves[index].items = saved
            }
        }
        let specs = hubShelves
        await withTaskGroup(of: (String, [Drama]?, String?).self) { group in
            for spec in specs {
                group.addTask {
                    await Self.fetchHubShelf(spec)
                }
            }
            for await (id, fetched, err) in group {
                guard hubLoads.isCurrent(generation),
                      let index = hubShelves.firstIndex(where: { $0.id == id })
                else { continue }
                hubShelves[index].loading = false
                if let fetched {
                    hubShelves[index].items = fetched
                    hubShelves[index].error = nil
                    if let board = hubShelves[index].board, !fetched.isEmpty {
                        RankingSnapshotStore.shared.save(board: board, items: fetched)
                    }
                } else {
                    hubShelves[index].error = err
                }
            }
        }
    }

    private func reloadHubShelf(_ shelfID: String) async {
        guard let index = hubShelves.firstIndex(where: { $0.id == shelfID }) else { return }
        hubShelves[index].loading = true
        hubShelves[index].error = nil
        let spec = hubShelves[index]
        let (_, fetched, err) = await Self.fetchHubShelf(spec)
        guard let currentIndex = hubShelves.firstIndex(where: { $0.id == shelfID }) else { return }
        hubShelves[currentIndex].loading = false
        if let fetched {
            hubShelves[currentIndex].items = fetched
            hubShelves[currentIndex].error = nil
            if let board = spec.board, !fetched.isEmpty {
                RankingSnapshotStore.shared.save(board: board, items: fetched)
            }
        } else {
            hubShelves[currentIndex].error = err
        }
    }

    private static func fetchHubShelf(_ spec: HubShelf) async -> (String, [Drama]?, String?) {
        do {
            if let board = spec.board {
                let page = try await CoreClient.shared.rankings(board: board, page: 1)
                return (spec.id, page.items, nil)
            }
            let page = try await CoreClient.shared.catalog(source: spec.source, page: 1, category: spec.category)
            return (spec.id, page.items, nil)
        } catch is CancellationError {
            return (spec.id, nil, nil)
        } catch {
            return (spec.id, nil, UserFacingError.message(for: error))
        }
    }

    @ViewBuilder
    private var catalogContent: some View {
        if loading && items.isEmpty {
            TheaterSkeleton()
        } else if let error, items.isEmpty {
            TVFailureView(message: UserFacingError.message(for: error)) {
                Task { await reload(firstPage: true) }
            }
            .padding(.vertical, 90)
        } else if items.isEmpty {
            TVStatusView(
                icon: "sparkles",
                title: "暂无内容",
                message: "换个分类或站源看看。",
                expands: false
            )
            .padding(.vertical, 90)
        } else {
            VStack(spacing: 32) {
                // 当前列表的第一部做「今日主推」，网格从第二部开始。
                if let featured = items.first {
                    FeaturedBanner(drama: featured) {
                        launcher.play(featured, store: store)
                    }
                    .padding(.horizontal, Self.bannerInset - TVTheme.posterPageInset)
                }
                TVPosterGrid(
                    items: Array(items.dropFirst()),
                    showRank: isRankingMode,
                    onReachEnd: { Task { await loadMore() } },
                    onPlay: { launcher.play($0, store: store) },
                    loadingID: launcher.loadingDramaID,
                    firstRank: 2
                )
                if loading && !isSwitching && !showingSaved {
                    TVLoadingView("正在加载更多…")
                        .padding(.vertical, 24)
                }
            }
            .opacity(isSwitching ? 0.5 : 1)
            .animation(.easeInOut(duration: 0.2), value: isSwitching)
        }
    }

    /// 「今日主推」离屏幕边缘 80 pt（tvOS 安全区），网格仍用海报页边距。
    private static let bannerInset: CGFloat = 80

    /// 换分类后第一页还没回来、且网格里还有旧内容：变暗 + 转圈（首屏仍用整块加载视图）。
    private var isSwitching: Bool { firstPageLoads > 0 && !items.isEmpty && !showingSaved }

    /// 首屏还空着时先放上次存下的内容：榜单用本地快照，分类用核心缓存的片库（都不联网）。
    private func showSavedContent() async {
        if isRankingMode {
            guard let saved = RankingSnapshotStore.shared.snapshot(board: selectedBoard) else { return }
            items = saved
        } else {
            guard let page = try? await CoreClient.shared.cached(source: appState.selectedSource, category: selectedCategory),
                  !page.items.isEmpty
            else { return }
            items = page.items
        }
        showingSaved = true
    }

    private var sourceRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(SourceSite.available(allSources: appState.allSources)) { site in
                    TVChip(title: site.name, isSelected: site.id == appState.selectedSource) {
                        // 切到红果默认展开榜单，其他站源默认全部。
                        selectedCategory = site.id == "hongguo" ? Self.rankingCategoryId : ""
                        appState.selectedSource = site.id
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
        }
    }

    /// 分类 + 榜单同一行：红果站源的榜单排在最前（「全部」之前），
    /// 「红果榜单」标签隐藏、只展示榜单列表；点哪个只切内容、不收起；不自动滚动。
    private var categoryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                // 榜单：仅红果站源有，排在「全部」之前；「红果榜单」标签隐藏，只展示榜单列表。
                if appState.selectedSource == "hongguo" {
                    ForEach(rankingBoards) { board in
                        TVChip(
                            title: board.name,
                            isSelected: board.id == selectedBoard
                        ) {
                            // 点榜单直接进榜单模式（若当前在分类模式）。
                            selectedCategory = Self.rankingCategoryId
                            selectedBoard = board.id
                        }
                    }
                }
                ForEach(categories) { category in
                    TVChip(title: category.name, isSelected: category.id == selectedCategory) {
                        selectedCategory = category.id
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
        }
    }

    // MARK: - 数据加载（业务逻辑与原版一致）

    private func reload(firstPage: Bool) async {
        if firstPage {
            page = 1
            firstPageLoads += 1
        }
        defer {
            if firstPage { firstPageLoads -= 1 }
        }
        // 请求并行后，换了榜单 / 分类时慢的那次可能晚回来：每次加载领一个号，只有最新的能改界面。
        let generation = loads.begin()
        loading = true
        error = nil
        do {
            // 榜单列表（红果站源）先拿：它是核心里的固定列表，立刻返回（实测 0 秒），
            // 拿到就能选中榜单、先放上次存下的那一页；分类列表冷启动要联网（实测约 4 秒），放在后面。
            // 只在站源变化时拿一次；分类模式下拉取失败不报错（不影响看分类），榜单模式下拉取失败则报错。
            if firstPage, appState.selectedSource == "hongguo",
               rankingBoardsSource != appState.selectedSource {
                do {
                    let boards = try await CoreClient.shared.rankingBoards()
                    guard loads.isCurrent(generation) else { return }
                    rankingBoards = boards.filter { $0.source == "hongguo" }
                    rankingBoardsSource = appState.selectedSource
                } catch {
                    if isRankingMode { throw error }
                    // 分类模式：榜单拉取失败不阻塞，只展示分类。
                }
            }
            if isRankingMode,
               selectedBoard.isEmpty || !rankingBoards.contains(where: { $0.id == selectedBoard }) {
                // 榜单模式：默认选中第一个榜。
                selectedBoard = rankingBoards.first?.id ?? ""
            }
            // 首屏还空着：先放上次存下的内容（榜单快照或核心缓存的片库），再联网取新的。
            if firstPage, items.isEmpty, !isRankingMode || !selectedBoard.isEmpty {
                await showSavedContent()
                guard loads.isCurrent(generation) else { return }
            }
            // 分类列表：与模式无关，始终拉取，保证行里始终有子分类。
            // 只在站源变化时拿一次；榜单模式下拉取失败不报错（不影响看榜单），分类模式下拉取失败则报错。
            if firstPage, categoriesSource != appState.selectedSource {
                do {
                    let fetched = try await CoreClient.shared.categories(
                        source: appState.selectedSource
                    )
                    guard loads.isCurrent(generation) else { return }
                    // 核心返回的分类里可能自带「全部」，与本地的 .all 重复；
                    // 按名称去重，保留第一个（即本地的 .all）。
                    var seenNames = Set<String>()
                    categories = ([.all] + fetched).filter { seenNames.insert($0.name).inserted }
                    categoriesSource = appState.selectedSource
                } catch {
                    if !isRankingMode { throw error }
                    // 榜单模式：分类拉取失败不阻塞，只展示榜单。
                }
            }
            if isRankingMode {
                if selectedBoard.isEmpty {
                    items = []
                    hasMore = false
                    warning = ""
                } else {
                    let board = selectedBoard
                    let result = try await CoreClient.shared.rankings(board: board, page: page)
                    guard loads.isCurrent(generation) else { return }
                    if firstPage {
                        items = result.items
                        RankingSnapshotStore.shared.save(board: board, items: result.items)
                    } else {
                        items += result.items
                    }
                    hasMore = result.hasMore
                    warning = result.warning
                }
            } else {
                let result = try await CoreClient.shared.catalog(
                    source: appState.selectedSource, page: page, category: selectedCategory
                )
                guard loads.isCurrent(generation) else { return }
                if firstPage {
                    items = result.items
                } else {
                    items += result.items
                }
                hasMore = result.hasMore
                warning = result.warning
            }
        } catch {
            guard loads.isCurrent(generation) else { return }
            self.error = error.localizedDescription
        }
        showingSaved = false
        loading = false
    }

    private func loadMore() async {
        guard hasMore, !loading else { return }
        page += 1
        await reload(firstPage: false)
    }
}
