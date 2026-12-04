import AppKit
import Observation

@MainActor
@Observable
final class LidFoldController {
    enum Status: Equatable {
        case off
        case checking
        case ready
        case noSensor
        case permissionRequired
        case noDisplay
        case captureFailed(String)

        var message: String {
            switch self {
            case .off: ""
            case .checking: "Checking the MacBook lid sensor…"
            case .ready: "Ready. Lower the lid to see the fold."
            case .noSensor: "No compatible lid sensor is responding on this Mac."
            case .permissionRequired: "Allow Screen Recording for Ultra Mac in System Settings."
            case .noDisplay: "Waiting for the built-in display."
            case let .captureFailed(reason): reason
            }
        }
    }

    private(set) var status: Status = .off
    private(set) var canCalibrate = false
    @ObservationIgnored private var openAngle = 105.0
    @ObservationIgnored private var angle: Double?
    @ObservationIgnored private var lastAngle: Double?
    @ObservationIgnored private var missedReadings = 0
    @ObservationIgnored private var keepCaptureUntil: ContinuousClock.Instant?
    @ObservationIgnored private var renderer: LidFoldRenderer?
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var captureTask: Task<Void, Never>?
    @ObservationIgnored private var capture: LidFoldCapture?
    @ObservationIgnored private var observation: [NSObjectProtocol] = []
    @ObservationIgnored private var isAwake = true
    @ObservationIgnored private var isScreenAwake = true
    @ObservationIgnored private var isSessionActive = true

    func start(openAngle: Double) {
        self.openAngle = openAngle
        guard monitor == nil else { return }
        status = .checking
        observeWorkspace()
        monitor = Task { [weak self] in
            let sensor = LidAngleSensor()
            while !Task.isCancelled {
                guard self?.canMonitor == true else {
                    await sensor.disconnect()
                    try? await Task.sleep(for: .milliseconds(500))
                    continue
                }
                let reading = await sensor.read()
                guard !Task.isCancelled, let self else { break }
                let delay = process(reading)
                try? await Task.sleep(for: delay)
            }
            await sensor.disconnect()
        }
    }

    func stop() {
        monitor?.cancel()
        monitor = nil
        for token in observation { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        observation.removeAll()
        isAwake = true
        isScreenAwake = true
        isSessionActive = true
        missedReadings = 0
        reset(.off)
    }

    func calibrate() -> Double? {
        guard canCalibrate, let angle else { return nil }
        openAngle = angle
        stopCapture()
        lastAngle = angle
        return angle
    }

    private var canMonitor: Bool { isAwake && isScreenAwake && isSessionActive }

    private func process(_ reading: Double?) -> Duration {
        guard canMonitor else { return .milliseconds(500) }
        guard let reading else {
            missedReadings += 1
            if missedReadings < 3 { return .milliseconds(40) }
            reset(.noSensor)
            return .seconds(1)
        }
        missedReadings = 0
        angle = reading
        let calibratable = (55...165).contains(reading)
        if canCalibrate != calibratable { canCalibrate = calibratable }
        guard let screen = DisplayGeometry.builtInScreen(), let display = DisplayGeometry(screen) else {
            stopCapture()
            status = .noDisplay
            return .milliseconds(500)
        }
        if let capture, capture.display != display {
            stopCapture()
            status = .checking
        }
        if status != .ready && status != .permissionRequired {
            if case .captureFailed = status {
                // Re-arm after reopening to avoid rapid retries after a capture failure.
                guard LidFoldMotion.progress(forAngle: reading, openAngle: openAngle) == 0 else {
                    return .milliseconds(80)
                }
            }
            status = ScreenCapturer.hasPermission ? .ready : .permissionRequired
        }
        if status == .permissionRequired {
            guard ScreenCapturer.hasPermission else { return .seconds(1) }
            status = .ready
        }

        let now = ContinuousClock.now
        let target = LidFoldMotion.progress(forAngle: reading, openAngle: openAngle)
        let closingNearOpenAngle = reading <= openAngle + 8 && (lastAngle ?? reading) - reading >= 0.25
        lastAngle = reading
        if target > 0 || closingNearOpenAngle {
            keepCaptureUntil = now.advanced(by: .milliseconds(420))
            if capture == nil { startCapture(on: screen, display: display) }
        }
        capture?.setTarget(target)
        if capture?.isFlat == true, let keepCaptureUntil, now >= keepCaptureUntil {
            stopCapture()
        }
        return .milliseconds(capture != nil || reading <= openAngle + 12 ? 22 : 75)
    }

    private func startCapture(on screen: NSScreen, display: DisplayGeometry) {
        do {
            if renderer == nil { renderer = try LidFoldRenderer() }
        } catch {
            status = .captureFailed(error.localizedDescription)
            return
        }
        guard let renderer else { return }
        let capture = LidFoldCapture(screen: screen, display: display, renderer: renderer, hingeTravel: openAngle - 12)
        self.capture = capture
        captureTask = Task { [weak self, weak capture] in
            guard let capture, !Task.isCancelled else { return }
            do {
                try await capture.start { [weak self, weak capture] error in
                    guard let capture else { return }
                    self?.captureFailed(error, from: capture)
                }
            } catch {
                self?.captureFailed(error, from: capture)
            }
        }
    }

    private func captureFailed(_ error: Error, from session: LidFoldCapture) {
        guard capture === session else { return }
        stopCapture()
        status = ScreenCapturer.hasPermission ? .captureFailed(error.localizedDescription) : .permissionRequired
    }

    private func stopCapture() {
        captureTask?.cancel()
        captureTask = nil
        capture?.stop()
        capture = nil
        keepCaptureUntil = nil
    }

    private func reset(_ status: Status) {
        stopCapture()
        angle = nil
        lastAngle = nil
        if canCalibrate { canCalibrate = false }
        if self.status != status { self.status = status }
    }

    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        let events: [(Notification.Name, Bool, @MainActor @Sendable (LidFoldController, Bool) -> Void)] = [
            (NSWorkspace.willSleepNotification, false, { $0.isAwake = $1 }),
            (NSWorkspace.didWakeNotification, true, { $0.isAwake = $1 }),
            (NSWorkspace.screensDidSleepNotification, false, { $0.isScreenAwake = $1 }),
            (NSWorkspace.screensDidWakeNotification, true, { $0.isScreenAwake = $1 }),
            (NSWorkspace.sessionDidResignActiveNotification, false, { $0.isSessionActive = $1 }),
            (NSWorkspace.sessionDidBecomeActiveNotification, true, { $0.isSessionActive = $1 }),
        ]
        for (name, active, set) in events {
            observation.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    set(self, active)
                    if !active { self.reset(.checking) }
                }
            })
        }
    }
}
