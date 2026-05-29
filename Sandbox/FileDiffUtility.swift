//
//  FileDiffUtility.swift
//  Private Viewer
//
//  Utility for computing line-by-line differences between two text versions.
//

import Foundation

struct FileDiff {
    let oldLines: [String]
    let newLines: [String]
    let hunks: [DiffHunk]
    
    struct DiffHunk {
        let type: ChangeType
        let oldStart: Int
        let oldLines: Int
        let newStart: Int
        let newLines: Int
    }
    
    enum ChangeType: String {
        case equal = "unchanged"
        case add = "added"
        case delete = "deleted"
        case modify = "modified"
    }
}

final class FileDiffUtility {
    /// Compute the difference between two text versions.
    /// - Parameters:
    ///   - oldText: The original text version
    ///   - newText: The new text version
    /// - Returns: A structured diff with hunks indicating changes.
    static func computeDiff(oldText: String, newText: String) -> FileDiff {
        let oldLines = oldText.components(separatedBy: .newlines)
        let newLines = newText.components(separatedBy: .newlines)
        
        // Simple implementation using Myers diff algorithm
        let (hunks, _) = diff(
            old: oldLines,
            new: newLines
        )
        
        return FileDiff(
            oldLines: oldLines,
            newLines: newLines,
            hunks: hunks.map { hunk in
                FileDiff.DiffHunk(
                    type: hunk.type,
                    oldStart: hunk.oldStart + 1,
                    oldLines: hunk.oldLines,
                    newStart: hunk.newStart + 1,
                    newLines: hunk.newLines
                )
            }
        )
    }
    
    // Simplified Myers diff implementation
    private static func diff(old: [String], new: [String]) -> ([Hunk], Bool) {
        let n = old.count
        let m = new.count
        var V: [[Int]] = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        var D: [[Int]] = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        
        // Compute edit script
        for i in 1...n {
            for j in 1...m {
                if old[i-1] == new[j-1] {
                    V[i][j] = V[i-1][j-1] + 1
                } else if V[i-1][j] >= V[i][j-1] {
                    V[i][j] = V[i-1][j]
                } else {
                    V[i][j] = V[i][j-1]
                }
            }
        }
        
        // Backtrack to find hunks
        var i = n
        var j = m
        var hunks: [Hunk] = []
        var currentHunk: Hunk?
        
        while i > 0 || j > 0 {
            if i > 0 && j > 0 && old[i-1] == new[j-1] {
                // Equal line
                addLineToHunk(&currentHunk, type: .equal, line: old[i-1])
                i -= 1
                j -= 1
            } else if j > 0 && (i == 0 || V[i][j-1] >= V[i-1][j]) {
                // Addition
                addLineToHunk(&currentHunk, type: .add, line: new[j-1])
                j -= 1
            } else {
                // Deletion
                addLineToHunk(&currentHunk, type: .delete, line: old[i-1])
                i -= 1
            }
        }
        
        if let hunk = currentHunk {
            hunks.append(hunk)
        }
        
        return (hunks.reversed(), true)
    }
    
    private static func addLineToHunk(_ hunk: inout Hunk?, type: FileDiff.ChangeType, line: String) {
        if hunk == nil || hunk!.type != type {
            let newHunk = Hunk(
                type: type,
                oldStart: type == .add ? 0 : (hunk?.oldStart ?? 0) + (type == .delete ? 1 : 0),
                oldLines: type == .add ? 0 : 1,
                newStart: type == .delete ? 0 : (hunk?.newStart ?? 0) + (type == .add ? 1 : 0),
                newLines: type == .delete ? 0 : 1
            )
            hunk = newHunk
        } else {
            hunk!.oldLines += (type == .delete ? 1 : 0)
            hunk!.newLines += (type == .add ? 1 : 0)
        }
    }
    
    private struct Hunk {
        let type: FileDiff.ChangeType
        var oldStart: Int
        var oldLines: Int
        var newStart: Int
        var newLines: Int
    }
}