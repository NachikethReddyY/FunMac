import AppKit
import Darwin
import FunMacCore

let cursorHider = SystemCursorHider()
atexit {
    // WindowServer releases the connection when the process exits. When exit
    // runs on the main thread, explicitly balance any outstanding hide first.
    guard pthread_main_np() != 0 else { return }
    MainActor.assumeIsolated { cursorHider.show() }
}

let terminationSignals = [SIGTERM, SIGINT, SIGHUP].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler {
        MainActor.assumeIsolated { cursorHider.show() }
        exit(128 + number)
    }
    source.resume()
    return source
}

let app = NSApplication.shared
let delegate = AppDelegate(cursorHider: cursorHider)
app.delegate = delegate
withExtendedLifetime(terminationSignals) { app.run() }
