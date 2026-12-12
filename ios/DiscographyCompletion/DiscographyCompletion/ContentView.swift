import SwiftUI
import UniformTypeIdentifiers

/// 全曲制覇率の単体画面。
/// ガラスは標準部品（ツールバー・セグメンテッド・主ボタン）に任せ、
/// 本文と一覧は紙色の静かな面に置く（ui-direction.md 準拠）。
struct ContentView: View {
    @EnvironmentObject private var store: MusicStore
    @State private var showingImporter = false
    @State private var selectedArtist = ContentView.favoriteArtists[0]
    @State private var customArtist = ""
    @State private var catalog: [CatalogTrack] = []
    @State private var catalogArtist = ""
    @State private var catalogMessage: String? = nil
    @State private var isFetchingCatalog = false
    @State private var listMode: ListMode = .unplayed
    @State private var shareItem: ShareItem? = nil
    @State private var showingClearConfirm = false

    enum ListMode: String, CaseIterable {
        case unplayed = "未聴"
        case played = "聴いた"
    }

    static let favoriteArtists = [
        "9Lana", "Ado", "back number", "DECO*27", "Kanaria", "King Gnu",
        "大森元貴", "Mrs. GREEN APPLE", "なとり", "siip", "RADWIMPS",
        "Official髭男dism", "nqrse", "SEKAI NO OWARI", "syudou", "Vaundy",
        "ずっと真夜中でいいのに。", "ヨルシカ", "ロクデナシ", "内緒のピアス", "米津玄師",
    ]

    private var artist: String {
        customArtist.isEmpty ? selectedArtist : customArtist
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.spaceL) {
                    if let aggregate = store.aggregate {
                        summarySection(aggregate)
                        artistSection(aggregate)
                        discographySection(aggregate)
                    } else {
                        emptySection
                    }
                    if let message = store.statusMessage {
                        HStack(spacing: Theme.spaceS) {
                            if store.isImporting { ProgressView() }
                            Text(message).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Text("再生履歴は端末内でのみ処理します。カタログ取得のときだけ、"
                         + "アーティスト名をApple（iTunes Search API）へ送ります。"
                         + "制覇率はApple Music（日本）のカタログ基準で、Spotifyとはずれることがあります。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(Theme.spaceM)
            }
            .background(Theme.pageBackground)
            .navigationTitle("全曲制覇率")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingImporter = true
                    } label: {
                        Label("履歴を読み込む", systemImage: "square.and.arrow.down")
                    }
                    .disabled(store.isImporting)
                }
                if store.aggregate != nil {
                    ToolbarItem(placement: .secondaryAction) {
                        Button(role: .destructive) {
                            showingClearConfirm = true
                        } label: {
                            Label("履歴の集計を削除", systemImage: "trash")
                        }
                    }
                }
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.zip, .json]
            ) { result in
                if case .success(let url) = result {
                    store.importFile(url: url)
                }
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(items: [item.url])
            }
            .confirmationDialog("履歴の集計を削除しますか？",
                                isPresented: $showingClearConfirm,
                                titleVisibility: .visible) {
                Button("削除する", role: .destructive) { store.clear() }
                Button("やめる", role: .cancel) {}
            } message: {
                Text("読み込み直せば元に戻ります。カタログのキャッシュは残ります。")
            }
            .onAppear { loadCachedCatalog() }
        }
    }

    private var emptySection: some View {
        VStack(alignment: .leading, spacing: Theme.spaceM) {
            Text("好きなアーティストの全曲のうち、\n何曲聴いたかを確かめます")
                .font(.headline)
            Text("SpotifyのExtended Streaming HistoryのZIP（またはJSON）を読み込むと、"
                 + "集計だけを端末内に保存します。生データは保持しません。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                showingImporter = true
            } label: {
                Label("履歴ZIP / JSONを選ぶ", systemImage: "folder")
                    .padding(.horizontal, Theme.spaceM)
            }
            .primaryButton()
        }
    }

    private func summarySection(_ aggregate: MusicAggregate) -> some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "履歴の概要")
            Card {
                VStack(spacing: Theme.spaceS) {
                    InfoRow(label: "総再生回数", value: "\(aggregate.totalPlays)回")
                    InfoRow(label: "曲の種類", value: "\(aggregate.tracks.count)曲")
                    InfoRow(label: "期間", value: "\(aggregate.firstDay) 〜 \(aggregate.lastDay)")
                }
            }
        }
    }

    /// 21組それぞれ、履歴の中で聴いた曲数。タップで下の詳細に切り替わる。
    private func artistSection(_ aggregate: MusicAggregate) -> some View {
        VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "追っているアーティスト", detail: "聴いた曲数")
            Card {
                VStack(spacing: Theme.spaceS) {
                    ForEach(Self.favoriteArtists, id: \.self) { name in
                        let count = playedTitles(aggregate, artist: name).count
                        Button {
                            selectedArtist = name
                            customArtist = ""
                            loadCachedCatalog()
                        } label: {
                            HStack {
                                Text(name)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                if name == artist {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Theme.accent)
                                }
                                Spacer()
                                Text("\(count)曲")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func discographySection(_ aggregate: MusicAggregate) -> some View {
        let played = playedTitles(aggregate, artist: artist)
        let catalogForArtist = catalogArtist == artist ? catalog : []
        let unplayed = catalogForArtist.filter {
            !played.contains(CatalogClient.normalize($0.title))
        }
        let playedCatalog = catalogForArtist.filter {
            played.contains(CatalogClient.normalize($0.title))
        }
        let shown = listMode == .unplayed ? unplayed : playedCatalog
        return VStack(alignment: .leading, spacing: Theme.spaceS) {
            SectionLabel(title: "全曲制覇率", detail: "iTunesカタログ基準・最大200曲")
            HStack(spacing: Theme.spaceS) {
                Picker("アーティスト", selection: $selectedArtist) {
                    ForEach(Self.favoriteArtists, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
                .tint(Theme.accent)
                .onChange(of: selectedArtist) { _, _ in
                    customArtist = ""
                    loadCachedCatalog()
                }
                TextField("または名前を入力", text: $customArtist)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .onSubmit { loadCachedCatalog() }
            }
            Button {
                fetchCatalog(artist: artist)
            } label: {
                if isFetchingCatalog {
                    ProgressView()
                } else {
                    Label("\(artist) のカタログを取得", systemImage: "music.note.list")
                        .padding(.horizontal, Theme.spaceS)
                }
            }
            .primaryButton()
            .disabled(isFetchingCatalog)

            if let catalogMessage {
                Text(catalogMessage).font(.caption).foregroundStyle(.secondary)
            }
            if !catalogForArtist.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: Theme.spaceS) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(Format.percent(Double(playedCatalog.count)
                                                / Double(catalogForArtist.count)))
                                .font(.title2.weight(.semibold))
                                .monospacedDigit()
                            Text("\(playedCatalog.count) / \(catalogForArtist.count)曲を聴取済み")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(playedCatalog.count),
                                     total: Double(max(catalogForArtist.count, 1)))
                            .tint(Theme.accent)

                        Picker("表示", selection: $listMode) {
                            ForEach(ListMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.top, Theme.spaceS)

                        if shown.isEmpty {
                            Text(listMode == .unplayed
                                 ? "未聴の曲はありません。全曲制覇です。"
                                 : "まだ聴いた曲がありません。")
                                .font(.subheadline).foregroundStyle(.secondary)
                        } else {
                            ForEach(shown.prefix(50)) { track in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(track.title).font(.subheadline).lineLimit(1)
                                    if !track.collection.isEmpty {
                                        Text(track.collection)
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                            }
                            if shown.count > 50 {
                                Text("ほか \(shown.count - 50)曲")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }

                        if !unplayed.isEmpty {
                            Button {
                                shareUnplayed(artist: artist, tracks: unplayed)
                            } label: {
                                Label("未聴曲リストを書き出す", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)
                            .tint(Theme.accent)
                            .padding(.top, Theme.spaceS)
                        }
                    }
                }
            }
        }
    }

    /// 履歴の中でそのアーティストとして聴いた曲名（正規化済み）の集合。
    private func playedTitles(_ aggregate: MusicAggregate, artist: String) -> Set<String> {
        Set(aggregate.tracks.values
            .filter { CatalogClient.artistMatches($0.artist, target: artist) }
            .map { CatalogClient.normalize($0.title) })
    }

    private func loadCachedCatalog() {
        if let cached = CatalogCache.load(artist: artist), !cached.isEmpty {
            catalog = cached
            catalogArtist = artist
            catalogMessage = "保存済みのカタログを表示しています。再取得すると最新になります。"
        } else {
            catalog = []
            catalogArtist = ""
            catalogMessage = nil
        }
    }

    private func fetchCatalog(artist: String) {
        isFetchingCatalog = true
        catalogMessage = nil
        Task {
            do {
                let tracks = try await CatalogClient.fetchSongs(artist: artist)
                catalog = tracks
                catalogArtist = artist
                if tracks.isEmpty {
                    catalogMessage = "カタログが見つかりませんでした。名前の表記を変えてみてください。"
                } else {
                    CatalogCache.save(artist: artist, tracks: tracks)
                    if tracks.count >= 200 {
                        catalogMessage = "200曲の上限に達しています。全曲ではない可能性があります。"
                    }
                }
            } catch {
                catalogMessage = "取得に失敗しました: \(error.localizedDescription)"
            }
            isFetchingCatalog = false
        }
    }

    private func shareUnplayed(artist: String, tracks: [CatalogTrack]) {
        let lines = tracks.map { track in
            track.collection.isEmpty
                ? track.title
                : "\(track.title)\t\(track.collection)"
        }
        let text = "\(artist) 未聴曲リスト（\(tracks.count)曲）\n"
            + lines.joined(separator: "\n") + "\n"
        if let url = DocStore.tempFile(name: "\(artist)-未聴曲.txt",
                                       data: Data(text.utf8)) {
            shareItem = ShareItem(url: url)
        }
    }
}
