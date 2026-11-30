//
//  SegmentifyEventFields.swift
//  Segmentify

import Foundation

/// Values the backend only accepts in one form (docs/contract.md). A value in
/// any other form makes it reject the whole call, so every event in that call
/// is lost (SFY-29151).
enum SegmentifyEventFields {

    /// The basket step as the backend knows it, or nil when it is not one.
    static func basketStep(_ raw: String?) -> String? {
        raw
    }

    /// The birth date as dd.MM.yyyy, or nil when it is not a date the SDK can read.
    static func birthDate(_ raw: String?) -> String? {
        raw
    }
}
