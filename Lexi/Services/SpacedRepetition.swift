import SwiftUI

enum RecallGrade: Int, CaseIterable, Identifiable {
    case forgot, difficult, remembered, easy

    var id: Int { rawValue }
    var title: String { ["Forgot", "Difficult", "Remembered", "Easy"][rawValue] }
    var color: Color {
        switch self {
        case .forgot: .red
        case .difficult: .orange
        case .remembered: .green
        case .easy: .blue
        }
    }
}

/// A small SM-2 style scheduler: each successful recall multiplies the gap by the word's ease;
/// forgetting resets the gap and lowers the ease, so hard words come back more often.
enum SRS {
    struct Schedule {
        var interval: Double  // days
        var ease: Double
        var reps: Int
    }

    static func next(_ grade: RecallGrade, for word: SavedWord) -> Schedule {
        var ease = word.srsEase
        let reps = word.srsReps
        var interval = word.srsInterval
        switch grade {
        case .forgot:
            return Schedule(interval: 0, ease: max(1.3, ease - 0.2), reps: 0)
        case .difficult:
            interval = reps == 0 ? 1 : max(interval + 1, interval * 1.2)
            ease = max(1.3, ease - 0.15)
        case .remembered:
            interval = reps == 0 ? 1 : reps == 1 ? 3 : max(interval + 1, interval * ease)
        case .easy:
            interval = reps == 0 ? 3 : reps == 1 ? 6 : max(interval + 2, interval * ease * 1.3)
            ease += 0.15
        }
        return Schedule(interval: min(interval.rounded(), 365), ease: ease, reps: reps + 1)
    }

    static func apply(_ grade: RecallGrade, to word: SavedWord, now: Date = .now) {
        let schedule = next(grade, for: word)
        word.srsInterval = schedule.interval
        word.srsEase = schedule.ease
        word.srsReps = schedule.reps
        if grade == .forgot {
            word.srsLapses += 1
            word.dueDate = now.addingTimeInterval(10 * 60)
        } else {
            let today = Calendar.current.startOfDay(for: now)
            word.dueDate = Calendar.current.date(byAdding: .day, value: Int(schedule.interval), to: today) ?? now
        }
        word.lastReviewed = now
    }

    /// Short label for when the word would come back, e.g. "3d".
    static func label(_ grade: RecallGrade, for word: SavedWord) -> String {
        if grade == .forgot { return "10 min" }
        let days = Int(next(grade, for: word).interval)
        if days < 30 { return "\(days)d" }
        if days < 365 { return "\(days / 30)mo" }
        return "1y"
    }

    /// A wrong quiz answer makes the word due again and slightly harder.
    static func recordQuiz(correct: Bool, for word: SavedWord, now: Date = .now) {
        if correct {
            word.quizCorrect += 1
        } else {
            word.quizWrong += 1
            word.dueDate = min(word.dueDate, now)
            word.srsEase = max(1.3, word.srsEase - 0.1)
        }
    }

    static var endOfToday: Date {
        Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) ?? .now
    }

    /// Consecutive days with at least one review, counting back from today
    /// (or yesterday, so the streak isn't lost before you've had a chance to review today).
    static func streak(from dates: [Date]) -> Int {
        let calendar = Calendar.current
        let days = Set(dates.map { calendar.startOfDay(for: $0) })
        var day = calendar.startOfDay(for: .now)
        if !days.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        var count = 0
        while days.contains(day) {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }
}

extension SavedWord {
    var isDue: Bool { dueDate < SRS.endOfToday }
    var isLearned: Bool { srsReps >= 2 }
    var mistakes: Int { srsLapses + quizWrong }
}
