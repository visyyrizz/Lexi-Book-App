# Lexi

Point your iPhone camera at a word in a physical book and instantly see what it means in the sentence you're reading.

Lexi is a vocabulary companion for people who read paper books. Tap a word on the page and you get a clear definition, pronunciation, what the word means in that exact sentence, and an everyday example. Save it to the book you're reading, ask follow-up questions, and revise with flashcards, quizzes and spaced repetition.

## Features

- **Scan a word.** Live camera with on-device text recognition. Tap a word and Lexi finds the full sentence around it, even across line breaks and hyphenated words.
- **Understand it.** A clear definition, phonetics and audio pronunciation, the meaning in your sentence, and an example sentence. Explanations come from Google Gemini, or from Apple's on-device model when no Gemini key is set or you're offline.
- **Ask about this word.** A chat for follow-up questions ("explain it more simply", "give me synonyms", "is it formal?") that already knows the word and your sentence.
- **Type a word.** For when the camera can't read the page.
- **Book collections.** One list per book, with covers found automatically from Open Library, or picked from Photos.
- **Revision mode.** Flashcards rated Forgot / Difficult / Remembered / Easy, quick quizzes (multiple choice, fill in the blank, in context, matching), spaced repetition, streaks and progress stats.
- **Export.** A clean, readable PDF of all your words, saved to the Files app.
- **Private by default.** Your library is stored only on your phone with SwiftData. No accounts and no server.

## Requirements

- iPhone on iOS 26 or later
- Xcode 26 or later on a Mac
- Optional: a free [Gemini API key](https://aistudio.google.com/api-keys) for the best explanations
- Optional: an iPhone with Apple Intelligence (iPhone 15 Pro or newer) for offline explanations

Lexi needs at least one of the two AI options: a Gemini key, or Apple Intelligence.

## Build and run

1. Clone the repo and open `Lexi.xcodeproj`.
2. Select the **Lexi** target, open **Signing & Capabilities**, choose your own Team, and change the bundle identifier to something unique.
3. Connect your iPhone, select it as the run destination, and press ⌘R.

With a free Apple ID the install expires after 7 days. `Reinstall Lexi.command` rebuilds and reinstalls with one double-click (update `BUNDLE_ID` in it first).

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). If you change `project.yml`, run `xcodegen generate`.

## Setting up Gemini (optional)

1. Create a free API key at [Google AI Studio](https://aistudio.google.com/api-keys).
2. In Lexi, tap the gear icon on the home screen, paste the key, and tap **Save and Test**.

The key is stored in the iPhone Keychain and is never part of the source code. Lexi sends Gemini only the word, its sentence and dictionary hints, plus any follow-up questions you ask. On Google's free tier, Google may use these requests to improve its products.

## How it works

| Part | Technology |
|---|---|
| UI | SwiftUI |
| Storage | SwiftData (on device) |
| Camera | AVFoundation |
| Text recognition | Vision |
| Word and sentence detection | NaturalLanguage |
| Explanations and chat | Gemini API, moving through the free-tier models from best to lowest as each daily quota runs out, with Apple Foundation Models as on-device fallback |
| Dictionary and pronunciation audio | [Free Dictionary API](https://dictionaryapi.dev) |
| Book covers | [Open Library](https://openlibrary.org) |
| PDF export | UIKit PDF renderer |

There are no third-party code dependencies.

## Project layout

```
Lexi/
  Models.swift              SwiftData models (books, words, review history)
  Services/                 OCR and sentence detection, dictionary, AI (Gemini and
                            on-device), chat, cover search, spaced repetition,
                            quizzes, PDF export, Keychain
  Views/                    SwiftUI screens
  Views/Revision/           Flashcards, quizzes and progress
tools/make_icon.swift       Generates the app icon
```

## Credits

- Definitions and pronunciation audio: [Free Dictionary API](https://dictionaryapi.dev)
- Book covers: [Open Library](https://openlibrary.org)
- Explanations: [Google Gemini](https://ai.google.dev) and Apple Foundation Models

## License

[MIT](LICENSE)
