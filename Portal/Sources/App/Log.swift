import Foundation

/// Thin wrapper over NSLog that compiles to a no-op in release builds.
///
/// Debug logs are useful while iterating on click-forwarding and click-through state,
/// but the noise is unwanted in a shipped app. Keeping a single funnel also makes it
/// easy to swap in `os.Logger` later without touching every call site.
enum Log {
    @inlinable
    static func debug(_ message: @autoclosure () -> String) {
        #if DEBUG
        NSLog("[Portal] \(message())")
        #endif
    }
}
