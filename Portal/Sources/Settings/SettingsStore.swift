import Foundation
import Combine

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) }
    }

    @Published var defaultFPS: Int {
        didSet { defaults.set(defaultFPS, forKey: Key.defaultFPS) }
    }

    @Published var defaultOpacity: Double {
        didSet { defaults.set(defaultOpacity, forKey: Key.defaultOpacity) }
    }

    @Published var alwaysOnTop: Bool {
        didSet { defaults.set(alwaysOnTop, forKey: Key.alwaysOnTop) }
    }

    @Published var pinsClickThrough: Bool {
        didSet { defaults.set(pinsClickThrough, forKey: Key.pinsClickThrough) }
    }

    private let defaults: UserDefaults

    private enum Key {
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let defaultFPS = "defaultFPS"
        static let defaultOpacity = "defaultOpacity"
        static let alwaysOnTop = "alwaysOnTop"
        static let pinsClickThrough = "pinsClickThrough"
    }

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.defaultFPS: 30,
            Key.defaultOpacity: 1.0,
            Key.alwaysOnTop: true,
            Key.pinsClickThrough: false,
        ])
        self.hasCompletedOnboarding = defaults.bool(forKey: Key.hasCompletedOnboarding)
        self.defaultFPS = defaults.integer(forKey: Key.defaultFPS)
        self.defaultOpacity = defaults.double(forKey: Key.defaultOpacity)
        self.alwaysOnTop = defaults.bool(forKey: Key.alwaysOnTop)
        self.pinsClickThrough = defaults.bool(forKey: Key.pinsClickThrough)
    }
}
