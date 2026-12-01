import Combine
import Foundation

/// 「Enterで改行」スイッチの状態を UserDefaults に保存する。
final class EnterNewlineSetting: ObservableObject {
    static let key = "polyphony.enterNewlineEnabled"

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.key)
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if defaults.object(forKey: Self.key) == nil {
            isEnabled = true
        } else {
            isEnabled = defaults.bool(forKey: Self.key)
        }
    }
}
