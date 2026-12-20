import AVFoundation

/// Plays dictionary audio when available, otherwise falls back to the system voice.
@MainActor
final class SpeechService {
    static let shared = SpeechService()
    private var player: AVPlayer?
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ word: String, audioURL: URL?) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer.stopSpeaking(at: .immediate)
        player?.pause()

        if let audioURL {
            player = AVPlayer(url: audioURL)
            player?.play()
        } else {
            let utterance = AVSpeechUtterance(string: word)
            utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85
            synthesizer.speak(utterance)
        }
    }
}
