import Foundation

// MARK: - 集計モデル（生データは保持しない）

struct TrackStat: Codable, Sendable {
    var artist: String
    var title: String
    var plays: Int = 0
    var msPlayed: Int = 0
    var firstPlayed: String = ""   // yyyy-MM-dd
    var lastPlayed: String = ""

    var key: String { artist + "\u{1}" + title }
}

struct MusicAggregate: Codable, Sendable {
    var totalPlays: Int = 0
    var totalMs: Int = 0
    var firstDay: String = ""
    var lastDay: String = ""
    var tracks: [String: TrackStat] = [:]
    var importedAt: Date = Date()
}

// MARK: - 履歴パーサ

enum HistoryParser {
    /// ZIP（Spotify Extended Streaming History）または JSON を集計する。
    /// 全曲制覇率に必要な「どの曲を何回聴いたか」だけを残し、生データは捨てる。
    static func parse(fileName: String, data: Data) throws -> MusicAggregate {
        var jsonDatas: [Data] = []
        if fileName.lowercased().hasSuffix(".zip") {
            let zip = try ZipArchive(data: data)
            let candidates = zip.entries.filter { entry in
                !entry.isDirectory && entry.pathExtension == "json"
                    && (entry.fileName.hasPrefix("Streaming_History")
                        || entry.fileName.hasPrefix("endsong")
                        || entry.fileName.hasPrefix("StreamingHistory"))
            }
            let targets = candidates.isEmpty
                ? zip.entries.filter { !$0.isDirectory && $0.pathExtension == "json" }
                : candidates
            for entry in targets {
                if let extracted = try? zip.extract(entry, from: data) {
                    jsonDatas.append(extracted)
                }
            }
            if jsonDatas.isEmpty {
                throw ZipError.corrupt("ZIPの中に再生履歴JSONが見つかりませんでした")
            }
        } else {
            jsonDatas = [data]
        }

        var aggregate = MusicAggregate()
        for jsonData in jsonDatas {
            try accumulate(jsonData: jsonData, into: &aggregate)
        }
        if aggregate.totalPlays == 0 {
            throw ZipError.corrupt("再生履歴として読める記録がありませんでした")
        }
        aggregate.importedAt = Date()
        return aggregate
    }

    private static func accumulate(jsonData: Data, into aggregate: inout MusicAggregate) throws {
        guard let array = try JSONSerialization.jsonObject(with: jsonData) as? [[String: Any]] else {
            throw ZipError.corrupt("JSONの形式が想定と違います（配列ではありません）")
        }
        for item in array {
            // Extended形式と簡易形式の両対応
            let title = (item["master_metadata_track_name"] as? String)
                ?? (item["trackName"] as? String)
            let artist = (item["master_metadata_album_artist_name"] as? String)
                ?? (item["artistName"] as? String)
            guard let title, let artist, !title.isEmpty else { continue }
            let ms = (item["ms_played"] as? Int) ?? (item["msPlayed"] as? Int) ?? 0
            let ts = (item["ts"] as? String) ?? (item["endTime"] as? String) ?? ""
            let day = dayString(from: ts)

            aggregate.totalPlays += 1
            aggregate.totalMs += ms
            if !day.isEmpty {
                if aggregate.firstDay.isEmpty || day < aggregate.firstDay {
                    aggregate.firstDay = day
                }
                if day > aggregate.lastDay { aggregate.lastDay = day }
            }

            let key = artist + "\u{1}" + title
            var stat = aggregate.tracks[key] ?? TrackStat(artist: artist, title: title)
            stat.plays += 1
            stat.msPlayed += ms
            if !day.isEmpty {
                if stat.firstPlayed.isEmpty || day < stat.firstPlayed { stat.firstPlayed = day }
                if day > stat.lastPlayed { stat.lastPlayed = day }
            }
            aggregate.tracks[key] = stat
        }
    }

    /// ISO8601（UTC）または "yyyy-MM-dd HH:mm" を日本時間の日付に変換する。
    static func dayString(from ts: String) -> String {
        if ts.count >= 10, ts.contains("T") {
            let formatter = ISO8601DateFormatter()
            if let date = formatter.date(from: ts) {
                return Format.dayKey.string(from: date)
            }
            return String(ts.prefix(10))
        }
        if ts.count >= 10 {
            return String(ts.prefix(10))
        }
        return ""
    }
}

// MARK: - ストア

@MainActor
final class MusicStore: ObservableObject {
    @Published var aggregate: MusicAggregate? = nil
    @Published var isImporting = false
    @Published var statusMessage: String? = nil

    init() {
        aggregate = DocStore.load(MusicAggregate.self, from: "music-aggregate.json")
    }

    func importFile(url: URL) {
        isImporting = true
        statusMessage = "読み込み中…"
        let name = url.lastPathComponent
        Task {
            do {
                let data = try readScopedData(url)
                statusMessage = "集計中…（記録が多いと少し時間がかかります）"
                let result = try await Task.detached(priority: .userInitiated) {
                    try HistoryParser.parse(fileName: name, data: data)
                }.value
                aggregate = result
                DocStore.save(result, to: "music-aggregate.json")
                statusMessage = nil
            } catch {
                statusMessage = (error as? LocalizedError)?.errorDescription
                    ?? error.localizedDescription
            }
            isImporting = false
        }
    }

    func clear() {
        aggregate = nil
        DocStore.remove("music-aggregate.json")
    }
}
