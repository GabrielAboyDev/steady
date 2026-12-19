import AVFoundation
import Foundation

extension AVSpeechSynthesisVoice {
    /// The saved voice, or the most natural one installed for the current
    /// language. A saved identifier that is no longer offered (a compact or
    /// novelty voice picked before they were hidden, or one the user has
    /// since deleted) falls back the same way rather than speaking in it.
    static func preferred(identifier: String?) -> AVSpeechSynthesisVoice? {
        if let identifier, let voice = AVSpeechSynthesisVoice(identifier: identifier),
            voice.soundsNatural
        {
            return voice
        }
        return bestInstalled()
    }

    /// The best Enhanced or Premium voice installed for the current language:
    /// one in the user's own region first, then one in any other region,
    /// because a natural voice with a different accent still beats a robotic
    /// one with the right accent.
    ///
    /// Only with none of those installed does this return the small "compact"
    /// voice every device ships with. That is the one thing Steady cannot
    /// rule out: only iOS Settings can download a better voice, and Blind
    /// mode going silent would be worse than Blind mode sounding synthetic.
    static func bestInstalled() -> AVSpeechSynthesisVoice? {
        let localeCode = currentLanguageCode()
        if let cached = BestVoiceCache.shared.voice(for: localeCode) {
            return cached
        }
        let best = naturalVoices().max {
            ($0.language == localeCode ? 1 : 0, $0.quality.naturalness, $1.name)
                < ($1.language == localeCode ? 1 : 0, $1.quality.naturalness, $0.name)
        }
        let voice = best ?? AVSpeechSynthesisVoice(language: localeCode)
        BestVoiceCache.shared.store(voice, for: localeCode)
        return voice
    }

    /// Installed Enhanced and Premium voices for the current language, the
    /// most natural first. The compact voices are left out: they are the ones
    /// that sound like a machine.
    static func naturalVoices() -> [AVSpeechSynthesisVoice] {
        let languageCode = Locale.current.language.languageCode?.identifier ?? "en"
        return speechVoices()
            .filter { $0.language.hasPrefix(languageCode) && $0.soundsNatural }
            .sorted {
                ($1.quality.naturalness, $0.displayName, $0.language)
                    < ($0.quality.naturalness, $1.displayName, $1.language)
            }
    }

    /// A human voice in the Enhanced or Premium tier.
    var soundsNatural: Bool {
        soundsHuman && quality.naturalness > 0
    }

    /// The voice's name without the "(Enhanced)" or "(Premium)" iOS appends to
    /// it, for lists that already say which tier a voice is.
    var displayName: String {
        guard let suffix = name.range(of: " (", options: .backwards), name.hasSuffix(")") else {
            return name
        }
        return String(name[..<suffix.lowerBound])
    }

    /// Apple ships two families that are deliberately not human: the novelty
    /// set (Bubbles, Zarvox, Whisper, Bells, Cellos…) under the legacy
    /// `com.apple.speech.synthesis.voice.` prefix, and the Eloquence formant
    /// voices (Eddy, Flo, Grandma, Rocko…). The real ones live under
    /// `com.apple.voice.` and `com.apple.ttsbundle.`, plus Personal Voice.
    var soundsHuman: Bool {
        !Self.syntheticFamilies.contains { identifier.hasPrefix($0) }
    }

    private static let syntheticFamilies = [
        "com.apple.speech.synthesis.voice.",
        "com.apple.eloquence.",
    ]
}

extension AVSpeechSynthesisVoiceQuality {
    /// Orders the tiers by how human they sound: compact, Enhanced, Premium.
    /// The raw values happen to run the same way, but nothing promises that.
    var naturalness: Int {
        switch self {
        case .premium: return 2
        case .enhanced: return 1
        default: return 0
        }
    }

    /// The tier's name as iOS Settings shows it, or `nil` for the compact
    /// voices every device ships with.
    var tierTitle: String? {
        switch self {
        case .premium: return "Premium"
        case .enhanced: return "Enhanced"
        default: return nil
        }
    }
}

/// Remembers the answer to `bestInstalled()`. Blind mode asks for a voice on
/// every key, and listing every installed voice each time is too slow for
/// that. Dropped whenever the user downloads or deletes a voice.
private final class BestVoiceCache {
    static let shared = BestVoiceCache()

    private var languageCode: String?
    private var cached: AVSpeechSynthesisVoice?
    private let lock = NSLock()

    private init() {
        if #available(iOS 17.0, *) {
            NotificationCenter.default.addObserver(
                forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification,
                object: nil, queue: nil
            ) { [weak self] _ in self?.clear() }
        }
    }

    func voice(for languageCode: String) -> AVSpeechSynthesisVoice? {
        lock.lock()
        defer { lock.unlock() }
        return self.languageCode == languageCode ? cached : nil
    }

    func store(_ voice: AVSpeechSynthesisVoice?, for languageCode: String) {
        lock.lock()
        defer { lock.unlock() }
        self.languageCode = languageCode
        cached = voice
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        languageCode = nil
        cached = nil
    }
}

/// Speaks short key names for blind mode, cutting off whatever it was saying.
final class KeySpeaker: NSObject, ObservableObject {

    private let synthesizer = AVSpeechSynthesizer()
    /// Runs once the utterance just started finishes start to end. A later
    /// `speak` call cuts the current one off before this fires — the
    /// synthesizer reports that as a cancellation, never a finish — so this
    /// only ever runs for a reading nothing interrupted.
    private var completion: (() -> Void)?

    override init() {
        super.init()
        // The synthesizer brings up its own audio session: a keyboard
        // extension may not be allowed to configure the app-wide one.
        synthesizer.usesApplicationAudioSession = false
        synthesizer.delegate = self
    }

    func speak(_ text: String, voiceIdentifier: String?, onFinish: (() -> Void)? = nil) {
        synthesizer.stopSpeaking(at: .immediate)
        completion = onFinish
        let utterance = AVSpeechUtterance(attributedString: Self.pronounced(text))
        utterance.voice = .preferred(identifier: voiceIdentifier)
        utterance.rate = text.count <= 1 ? 0.58 : AVSpeechUtteranceDefaultSpeechRate
        utterance.preUtteranceDelay = 0
        utterance.postUtteranceDelay = 0
        synthesizer.speak(utterance)
    }

    /// Letter names are spoken in lowercase so the voice does not add its own
    /// "capital" — but a lone lowercase "a" is read as the article. Pin that
    /// one word to the letter's name; every other letter already reads as
    /// itself. Voices without IPA support fall back to the plain text.
    static func pronounced(_ text: String) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text)
        guard text.split(separator: " ").last == "a",
            let found = text.range(of: "a", options: .backwards)
        else { return result }
        let range = NSRange(found, in: text)
        result.addAttribute(
            NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute), value: "eɪ", range: range)
        return result
    }
}

extension KeySpeaker: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let callback = completion
        completion = nil
        DispatchQueue.main.async { callback?() }
    }
}
