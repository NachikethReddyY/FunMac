import AppKit

/// Plays the tap sound. Uses a built-in macOS system sound, so no audio
/// assets ship with the app.
public enum PokeSound {
    public static let systemSoundName = "Pop"

    /// Whether a tap at `volume` should make any sound at all.
    public static func shouldPlay(volume: Double) -> Bool {
        PokeSettingsRules.volume(volume) > 0
    }

    /// Plays the tap sound at `volume` (clamped to 0...1). Does nothing when
    /// the volume is zero or the system sound is missing.
    @MainActor
    public static func play(volume: Double) {
        guard shouldPlay(volume: volume),
              let sound = NSSound(named: NSSound.Name(systemSoundName))
        else {
            return
        }
        // NSSound(named:) hands back a shared instance, so restart it rather
        // than letting a fast second click be ignored while the first plays.
        sound.stop()
        sound.volume = Float(PokeSettingsRules.volume(volume))
        sound.play()
    }
}
