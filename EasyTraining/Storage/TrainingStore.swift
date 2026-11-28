import Foundation
import SwiftUI

/// メニューとラン記録の保存先。
///
/// iOS 14 対応のため SwiftData は使わず、Codable + JSON ファイルで保存する。
/// 記録が増えて検索や集計が必要になったら Core Data などへ置き換える想定
/// （画面側はこのクラスの API だけを使うので、置き換えの影響を小さくできる）。
final class TrainingStore: ObservableObject {
    @Published private(set) var plans: [TrainingPlan] = []
    @Published private(set) var sessions: [RunSession] = []

    private let directory: URL
    private let plansFile = "plans.json"
    private let sessionsFile = "sessions.json"

    /// - Parameter directory: 保存先。テストでは一時ディレクトリを渡す。
    init(directory: URL? = nil) {
        let fileManager = FileManager.default
        self.directory = directory ?? fileManager
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("EasyTraining", isDirectory: true)
        try? fileManager.createDirectory(at: self.directory, withIntermediateDirectories: true)
        load()
    }

    // MARK: メニュー

    func upsert(_ plan: TrainingPlan) {
        var plan = plan
        plan.updatedAt = Date()
        if let index = plans.firstIndex(where: { $0.id == plan.id }) {
            plans[index] = plan
        } else {
            plans.append(plan)
        }
        write(plans, to: plansFile)
    }

    func deletePlans(at offsets: IndexSet) {
        plans.remove(atOffsets: offsets)
        write(plans, to: plansFile)
    }

    func movePlans(from source: IndexSet, to destination: Int) {
        plans.move(fromOffsets: source, toOffset: destination)
        write(plans, to: plansFile)
    }

    // MARK: ラン記録

    func add(_ session: RunSession) {
        sessions.insert(session, at: 0)
        write(sessions, to: sessionsFile)
    }

    func deleteSessions(at offsets: IndexSet) {
        sessions.remove(atOffsets: offsets)
        write(sessions, to: sessionsFile)
    }

    // MARK: 読み書き

    private func load() {
        switch read([TrainingPlan].self, from: plansFile) {
        case .loaded(let loaded):
            plans = loaded
        case .missing, .corrupted:
            // 初回起動（または読めなかった場合）はテンプレートを用意する
            plans = PlanTemplates.all
            write(plans, to: plansFile)
        }

        if case .loaded(let loaded) = read([RunSession].self, from: sessionsFile) {
            sessions = loaded
        }
    }

    private enum ReadResult<T> {
        case loaded(T)
        case missing
        case corrupted
    }

    private func read<T: Decodable>(_ type: T.Type, from name: String) -> ReadResult<T> {
        let url = directory.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return .missing }
        do {
            return .loaded(try JSONDecoder().decode(type, from: data))
        } catch {
            // 読めないファイルは上書きで失わないよう退避しておく
            let backup = directory.appendingPathComponent("\(name).broken-\(Int(Date().timeIntervalSince1970))")
            try? FileManager.default.moveItem(at: url, to: backup)
            print("TrainingStore: \(name) を読み込めませんでした（\(backup.lastPathComponent) に退避）: \(error)")
            return .corrupted
        }
    }

    private func write<T: Encodable>(_ value: T, to name: String) {
        let url = directory.appendingPathComponent(name)
        do {
            let data = try JSONEncoder().encode(value)
            try data.write(to: url, options: .atomic)
        } catch {
            print("TrainingStore: \(name) を保存できませんでした: \(error)")
        }
    }
}
