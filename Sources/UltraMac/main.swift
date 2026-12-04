import AppKit
import Darwin
import UltraMacCore

let cursorHider = SystemCursorHider()
atexit {
    // WindowServer releases the connection when the process exits. When exit
    // runs on the main thread, explicitly balance any outstanding hide first.
    guard pthread_main_np() != 0 else { return }
    MainActor.assumeIsolated { cursorHider.show() }
}

let app = NSApplication.shared
let delegate = AppDelegate(cursorHider: cursorHider)
app.delegate = delegate

// A signal skips AppKit's quit, so run the same cleanup by hand: without it the
// cleanup model aborts the process on exit, and keys or volume stay changed.
let terminationSignals = [SIGTERM, SIGINT, SIGHUP].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler {
        MainActor.assumeIsolated {
            delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        }
        exit(128 + number)
    }
    source.resume()
    return source
}
withExtendedLifetime(terminationSignals) { app.run() }
