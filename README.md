# Lexi

Point your iPhone camera at a word in a physical book and instantly see what it means — in the sentence you're reading.

Lexi is a vocabulary companion for people who read paper books. Tap a word on the page and you get its definition, pronunciation, what it means in that exact sentence, and an example of everyday use. Save it to the book you're reading, then revise with flashcards, quizzes and spaced repetition.

## Features

- **Scan a word** — live camera + on-device text recognition. Tap a word; Lexi finds the full sentence around it, even across line breaks and hyphenated words.
- **Understand it** — dictionary definition, phonetics and audio, plus a contextual meaning and example sentence generated on-device by Apple Intelligence.
- **Type a word** — for when the camera can't read the page.
- **Book collections** — one list per book, with covers found automatically from Open Library (or picked from Photos).
- **Revision mode** — flashcards rated Forgot / Difficult / Remembered / Easy, quick quizzes (multiple choice, fill in the blank, in-context, matching), spaced repetition, streaks and progress stats.
- **Export** — a clean, readable PDF of all your words, saved to the Files app.
- **Private** — everything is stored on your phone with SwiftData. No accounts, no API keys.

## Requirements

- iPhone with Apple Intelligence (iPhone 15 Pro or newer), iOS 26+
- Xcode 26+ on a Mac

## Build and run

1. Clone the repo and open `Lexi.xcodeproj`.
2. Select the **Lexi** target → **Signing & Capabilities**, choose your own Team, and change the bundle identifier to something unique.
3. Connect your iPhone, select it as the run destination, and press ⌘R.

With a free Apple ID the install expires after 7 days; `Reinstall Lexi.command` rebuilds and reinstalls in one double-click (update `BUNDLE_ID` in it first).

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). If you change `project.yml`, run `xcodegen generate`.

## Project layout

```
Lexi/
  Models.swift              SwiftData models (books, words, review history)
  Services/                 OCR + sentence detection, dictionary, on-device AI,
                            cover search, spaced repetition, quizzes, PDF export
  Views/                    SwiftUI screens
  Views/Revision/           Flashcards, quizzes and progress
tools/make_icon.swift       Generates the app icon
```

## Credits

- Definitions and pronunciation audio: [Free Dictionary API](https://dictionaryapi.dev)
- Book covers: [Open Library](https://openlibrary.org)

## License

[MIT](LICENSE)
