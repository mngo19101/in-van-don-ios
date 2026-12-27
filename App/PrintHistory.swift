import Foundation
import CryptoKit

/// A local receipt means the Bluetooth send completed, never that paper was detected.
@MainActor
final class PrintHistory {
    private let store: UserDefaults
    private let key = "completedBluetoothLabels.v1"
    private var dates: [String:TimeInterval]
    init(store: UserDefaults = .standard) {
        self.store = store
        let cutoff = Date().timeIntervalSince1970 - 366 * 86400
        let saved = store.dictionary(forKey:key) as? [String:TimeInterval] ?? [:]
        dates = saved.filter { $0.value >= cutoff }
        if dates.count != saved.count { store.set(dates,forKey:key) }
    }
    private func fingerprint(_ owner:String,_ id:String) -> String {
        Data(SHA256.hash(data:Data((owner+"\n"+id).utf8))).base64EncodedString()
    }
    func contains(account:String,id:String) -> Bool {
        !account.isEmpty && !id.isEmpty && dates[fingerprint(account,id)] != nil
    }
    func mark(account:String,id:String) {
        guard !account.isEmpty, !id.isEmpty else { return }
        dates[fingerprint(account,id)] = Date().timeIntervalSince1970
        store.set(dates,forKey:key)
    }
}
