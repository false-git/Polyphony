import Foundation
import os
import WebKit

private let maintenanceLogger = Logger(
    subsystem: "net.wizard-limit.polyphony",
    category: "maintenance"
)

@MainActor
enum AccountDataStoreMaintenance {
    /// アカウントの Cookie・localStorage 等を削除し、identifier 自体も削除する。
    /// 失敗した場合は呼び出し側が一覧からアカウントを消さないこと。
    static func deleteDataStore(for id: UUID) async throws {
        let store = WKWebsiteDataStore(forIdentifier: id)
        await store.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        )
        try await WKWebsiteDataStore.remove(forIdentifier: id)
    }
}

@MainActor
enum AccountOrphanCleaner {
    /// 一覧にない identifier を返す。削除は行わない。
    static func orphanIDs(all: [UUID], keeping: Set<UUID>) -> [UUID] {
        all.filter { !keeping.contains($0) }
    }

    /// 一覧にないデータストアだけを削除する。
    /// 呼び出し側は、アカウント一覧の読み込みに成功した場合だけ呼ぶ。
    static func removeOrphans(keeping: Set<UUID>) async {
        let all = await WKWebsiteDataStore.allDataStoreIdentifiers
        let orphans = orphanIDs(all: all, keeping: keeping)
        guard !orphans.isEmpty else {
            maintenanceLogger.debug("no orphan data stores")
            return
        }

        var removed = 0
        for id in orphans {
            do {
                try await WKWebsiteDataStore.remove(forIdentifier: id)
                removed += 1
            } catch {
                maintenanceLogger.error("failed to remove an orphan data store")
            }
        }
        maintenanceLogger.notice("removed \(removed, privacy: .public) orphan data stores")
    }
}
