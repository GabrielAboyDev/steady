import AVFoundation
import SwiftUI

/// Lists the installed Enhanced and Premium voices for the current language,
/// letting the user pick which one the Practice tool and Blind mode speak in.
/// Tapping a row selects it and plays a short sample — the same "select and
/// preview in one tap" pattern ChatGPT's voice picker uses, rather than a
/// separate preview button.
///
/// Compact, novelty and formant voices are left out on purpose: they sound
/// like a machine. Only iOS can download the better tiers, so the footer says
/// where, and says so more loudly when none is installed yet.
struct VoicePickerView: View {

    @Binding var selection: String?
    @StateObject private var preview = VoicePreviewPlayer()

    private let voices = AVSpeechSynthesisVoice.naturalVoices()

    var body: some View {
        List {
            Section {
                row(
                    title: "Automatic",
                    detail: voices.isEmpty
                        ? "The basic voice, until a better one is downloaded."
                        : "The most natural voice installed for your language.",
                    isSelected: selection == nil || voices.isEmpty
                ) {
                    selection = nil
                    preview.play(sample: Self.sampleText, voiceIdentifier: nil)
                }
            } footer: {
                if voices.isEmpty { Text(Self.downloadSteps(haveSome: false)) }
            }

            if !voices.isEmpty {
                Section {
                    ForEach(voices, id: \.identifier) { voice in
                        row(
                            title: voice.displayName,
                            detail: Self.detail(for: voice),
                            isSelected: selection == voice.identifier
                        ) {
                            selection = voice.identifier
                            preview.play(sample: Self.sampleText, voiceIdentifier: voice.identifier)
                        }
                    }
                } footer: {
                    Text(Self.downloadSteps(haveSome: true))
                }
            }
        }
        .navigationTitle("Voice")
    }

    private static func downloadSteps(haveSome: Bool) -> String {
        let lead =
            haveSome
            ? "Steady only offers Premium and Enhanced voices, the ones that sound like a person. To add another, "
            : "No Premium or Enhanced voice is on this device yet. Those are the ones that sound like a person, and the only ones Steady offers. To add one, "
        return lead
            + "open the Settings app, then Accessibility, Spoken Content, Voices. Pick your language, then a voice, and download it. It will appear here."
    }

    /// "Premium · English (United States)": the tier when there is one, then
    /// the accent, because the same name ships in several.
    private static func detail(for voice: AVSpeechSynthesisVoice) -> String {
        let accent = Locale.current.localizedString(forIdentifier: voice.language) ?? voice.language
        guard let tier = voice.quality.tierTitle else { return accent }
        return "\(tier) · \(accent)"
    }

    private func row(
        title: String, detail: String, isSelected: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.textPrimary)
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Theme.brand)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private static let sampleText = "This is how I'll sound when I read your text out loud."
}

/// A tiny, highlight-free speech player just for auditioning a voice from the
/// picker — `SpeechReader` tracks word ranges for the Practice tool's
/// highlight/scrub UI, which a one-shot preview doesn't need.
private final class VoicePreviewPlayer: NSObject, ObservableObject {
    private let synthesizer = AVSpeechSynthesizer()

    func play(sample: String, voiceIdentifier: String?) {
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: sample)
        utterance.voice = .preferred(identifier: voiceIdentifier)
        synthesizer.speak(utterance)
    }
}
