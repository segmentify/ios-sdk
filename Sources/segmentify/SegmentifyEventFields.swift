//
//  SegmentifyEventFields.swift
//  Segmentify

import Foundation

/// Values the backend only accepts in one form (docs/contract.md). A value in
/// any other form makes it reject the whole call, so every event in that call
/// is lost (SFY-29151).
enum SegmentifyEventFields {

    /// commons BasketOperationsStepValue.
    private static let basketSteps: Set<String> = ["add", "remove", "clear"]

    /// The basket step as the backend knows it, or nil when it is not one.
    static func basketStep(_ raw: String?) -> String? {
        guard let step = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              basketSteps.contains(step) else {
            return nil
        }
        return step
    }

    /// The birth date as dd.MM.yyyy, or nil when it is not a date the SDK can
    /// read. ISO dates (yyyy-MM-dd) are converted, because they cannot be
    /// mistaken for another date.
    static func birthDate(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return nil
        }
        if let parts = numbers(in: value, separatedBy: ".", lengths: [2, 2, 4]) {
            return isRealDate(day: parts[0], month: parts[1], year: parts[2]) ? value : nil
        }
        if let parts = numbers(in: value, separatedBy: "-", lengths: [4, 2, 2]),
           isRealDate(day: parts[2], month: parts[1], year: parts[0]) {
            return String(format: "%02d.%02d.%04d", parts[2], parts[1], parts[0])
        }
        return nil
    }

    /// The numbers of `value` when it is made of digit groups of exactly these lengths.
    private static func numbers(in value: String, separatedBy separator: Character, lengths: [Int]) -> [Int]? {
        let groups = value.split(separator: separator, omittingEmptySubsequences: false)
        guard groups.count == lengths.count else {
            return nil
        }
        var numbers: [Int] = []
        for (group, length) in zip(groups, lengths) {
            guard group.count == length, group.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(group) else {
                return nil
            }
            numbers.append(number)
        }
        return numbers
    }

    /// False for a day that does not exist, such as 31 February or any day of year 0.
    private static func isRealDate(day: Int, month: Int, year: Int) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        return DateComponents(calendar: calendar, year: year, month: month, day: day).isValidDate
    }
}
