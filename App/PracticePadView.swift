import SwiftUI

/// A safe place to get used to the keyboard before using it everywhere (US-007).
///
/// This types into its own buffer using the same shared surface the extension
/// uses, so the resizing behaviour on show here is the real thing.
struct PracticePadView: View {

    @EnvironmentObject private var store: SharedStore
    @StateObject private var buffer = BufferTextSink(traits: PracticePadView.messageTraits)
    @StateObject private var controller = PredictionController()
    @StateObject private var composer = TextComposer()
    @StateObject private var reader = SpeechReader()
    /// Speaks each message as it is sent. A tapped bubble is read either way.
    /// Local to this screen, not a persisted preference.
    @State private var ttsEnabled = false
    /// The conversation so far. Held in memory only — never written to the
    /// app group — so it is gone when the app is closed.
    @State private var messages: [ChatMessage] = []
    /// The bubble being read aloud, so the word highlight lands on it.
    @State private var speakingID: UUID?

    struct ChatMessage: Identifiable, Equatable {
        let id = UUID()
        let text: String
    }

    /// A message field: Return says "send", and is off while the box is empty.
    private static let messageTraits: InputTraits = {
        var traits = InputTraits()
        traits.returnKeyType = .send
        traits.enablesReturnKeyAutomatically = true
        return traits
    }()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                chat
                draftBox
                KeyboardSurface(
                    store: store, controller: controller, composer: composer, sink: buffer,
                    onReturn: send
                )
                // The Names and Phrases panels take all the height they are
                // offered. They get first call on it, as they had when only a
                // spacer sat above them; the chat keeps a strip to itself.
                .layoutPriority(1)
            }
            .background(Theme.surfaceBase)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        ttsEnabled.toggle()
                        if !ttsEnabled { stopSpeaking() }
                    } label: {
                        Image(systemName: ttsEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    }
                    .accessibilityLabel(ttsEnabled ? "Text to speech on" : "Text to speech off")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Clear") {
                        stopSpeaking()
                        messages = []
                        buffer.text = ""
                        controller.refresh(context: "", isSecure: false)
                    }
                    .disabled(buffer.text.isEmpty && messages.isEmpty)
                }
            }
        }
    }

    // MARK: Sending and speaking

    /// Return: the draft becomes a bubble, and is spoken when voice is on.
    private func send() {
        let text = buffer.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let message = ChatMessage(text: text)
        messages.append(message)
        buffer.text = ""
        if ttsEnabled { speak(message) }
    }

    private func speak(_ message: ChatMessage) {
        reader.stop()
        speakingID = message.id
        reader.start(text: message.text, voiceIdentifier: store.settings.ttsVoiceIdentifier)
    }

    private func stopSpeaking() {
        reader.stop()
        speakingID = nil
    }

    // MARK: Chat

    private var chat: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .trailing, spacing: 8) {
                        if messages.isEmpty {
                            Text("Messages you send appear here.")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.textMuted)
                                .frame(maxWidth: .infinity)
                                .padding(.bottom, 12)
                        }
                        ForEach(messages) { message in
                            bubble(message).id(message.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    // As in Messages: the conversation sits on the text box and
                    // grows upwards, so the newest bubble is always just above
                    // where it was typed.
                    .frame(minHeight: geometry.size.height, alignment: .bottom)
                }
                .onChange(of: messages) { messages in
                    guard let last = messages.last else { return }
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 110, maxHeight: .infinity)
    }

    private func bubble(_ message: ChatMessage) -> some View {
        Button {
            speak(message)
        } label: {
            Text(bubbleText(for: message))
                .font(.system(size: 17))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Theme.brand)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
        .accessibilityIdentifier("chatBubble")
        .accessibilityLabel(message.text)
        .accessibilityHint("Reads this message aloud")
    }

    /// The message, with the word being spoken picked out while it is read.
    private func bubbleText(for message: ChatMessage) -> AttributedString {
        var attributed = AttributedString(message.text)
        if speakingID == message.id, reader.state != .idle,
            let wordRange = reader.currentWordRange,
            let attributedRange = Range(wordRange, in: attributed)
        {
            attributed[attributedRange].foregroundColor = Theme.brandDark
            attributed[attributedRange].backgroundColor = .white
        }
        return attributed
    }

    // MARK: Draft

    private var draftBox: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 0) {
                if buffer.text.isEmpty {
                    Text("Start typing…")
                        .font(.system(size: 19))
                        .foregroundStyle(Theme.textMuted)
                } else {
                    // Split on the real caret — not just appended at the end
                    // — so the space bar's press-and-drag trackpad has
                    // somewhere visible to move it to.
                    let offset = min(max(buffer.cursorOffset, 0), buffer.text.count)
                    let splitIndex = buffer.text.index(buffer.text.startIndex, offsetBy: offset)
                    Text(buffer.text[..<splitIndex])
                        .font(.system(size: 19))
                        .foregroundStyle(Theme.textPrimary)
                    Rectangle()
                        .fill(Theme.brand)
                        .frame(width: 2, height: 21)
                    Text(buffer.text[splitIndex...])
                        .font(.system(size: 19))
                        .foregroundStyle(Theme.textPrimary)
                }
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)
            // One static-text element with the plain, caret-free string
            // rather than the three children (before, caret, after) SwiftUI
            // would otherwise hand VoiceOver and the UI tests that key off
            // this identifier.
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(buffer.text.isEmpty ? "Start typing…" : buffer.text)
            .accessibilityIdentifier("practicePadText")
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Theme.surfaceRaised)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Theme.ruleHairline, lineWidth: 1)
            )

            if !controller.isEngineAvailable {
                Text("The bundled word list didn't load, so the keys won't resize.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.negative)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
