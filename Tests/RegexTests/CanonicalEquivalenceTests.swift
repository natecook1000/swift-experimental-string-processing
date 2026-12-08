//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2026 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
//
//===----------------------------------------------------------------------===//

import Testing
@testable @_spi(RegexBenchmark) @_spi(RegexBuilder) import _StringProcessing
@testable import _RegexParser

@Suite struct CanonicalEquivalenceTests {
  /// The three ASCII characters that are canonically equivalent to a
  /// non-ASCII character.
  static let asciiEquivalentScalars:
    [(ascii: Unicode.Scalar, nonASCII: Unicode.Scalar)] = [
    (";", "\u{037E}"),  // GREEK QUESTION MARK
    ("K", "\u{212A}"),  // KELVIN SIGN
    ("`", "\u{1FEF}"),  // GREEK VARIA
  ]

  @available(SwiftStdlib 5.7, *)
  @Test func matchInGraphemeSemanticsOnly() throws {
    for (ascii, nonASCII) in Self.asciiEquivalentScalars {
      #expect("\(ascii)" == "\(nonASCII)")
      let subject = "xx\(nonASCII)yy"

      let patterns = [
        String(ascii),
        "\(ascii)+",
        "xx\(ascii)yy",
        "\(ascii)y",
        "abcdef\(ascii)ghijkl",
      ]
      for pattern in patterns {
        let input = pattern.hasPrefix("abcdef")
          ? "abcdef\(nonASCII)ghijkl"
          : subject
        let grapheme = try Regex(pattern).matchingSemantics(.graphemeCluster)
        #expect(
          try grapheme.firstMatch(in: input) != nil,
          """
          /\(pattern)/ should match \
          U+\(String(nonASCII.value, radix: 16, uppercase: true)) \
          under grapheme semantics
          """)

        let scalarMode = try Regex(pattern).matchingSemantics(.unicodeScalar)
        #expect(
          try scalarMode.firstMatch(in: input) == nil,
          """
          /\(pattern)/ should not match \
          U+\(String(nonASCII.value, radix: 16, uppercase: true)) \
          under scalar semantics
          """)
      }
    }
  }

  @available(SwiftStdlib 5.7, *)
  @Test func caseInsensitiveLiteralsMatchEquivalents() throws {
    for (ascii, nonASCII) in Self.asciiEquivalentScalars {
      for pattern in ["(?i)\(ascii)", "(?i)a\(ascii)b", "(?i)\\Qa\(ascii)b\\E"] {
        let subject = pattern.contains("a\(ascii)b")
          ? "a\(nonASCII)b"
          : String(nonASCII)

        let grapheme = try Regex(pattern).matchingSemantics(.graphemeCluster)
        #expect(
          try grapheme.firstMatch(in: subject) != nil,
          """
          /\(pattern)/ should match \
          U+\(String(nonASCII.value, radix: 16, uppercase: true)) \
          under grapheme semantics
          """)
      }
    }
  }

  @available(SwiftStdlib 5.7, *)
  @Test func combiningMarkPreventsMatch() throws {
    for (ascii, nonASCII) in Self.asciiEquivalentScalars {
      for spelling in [ascii, nonASCII] {
        let cluster = "\(spelling)\u{0301}"
        #expect(
          try Regex(String(ascii)).wholeMatch(in: cluster) == nil,
          "/\(ascii)/ should not whole-match \(cluster.unicodeScalars.count) scalars")
        #expect(
          try Regex(String(ascii)).firstMatch(in: "x\(cluster)y") == nil,
          "/\(ascii)/ should not match inside a combining sequence")
        #expect(
          try Regex("\(ascii)+").firstMatch(in: "x\(cluster)y") == nil)
      }
    }
  }

  /// Case-insensitive matching of a single ASCII scalar under scalar
  /// semantics must accept exactly the scalars whose lowercase mapping equals
  /// the pattern's -- not just the ASCII upper/lowercase pair. In particular,
  /// U+212A KELVIN SIGN lowercases to "k", so `(?i)k` has to match it.
  @available(SwiftStdlib 5.7, *)
  @Test func caseInsensitiveASCIIScalarMatchesAllCaseVariants() throws {
    // Everything that case-folds to each ASCII letter, found by brute force
    // rather than hard-coded, so the test states the rule instead of a list.
    var variants: [Unicode.Scalar: [Unicode.Scalar]] = [:]
    for scalar in allScalars {
      let lower = scalar.properties.lowercaseMapping
      guard lower.unicodeScalars.count == 1,
            let target = lower.unicodeScalars.first,
            target.isASCII, target.properties.isCased
      else { continue }
      variants[target, default: []].append(scalar)
    }
    #expect(variants.count == 26)
    #expect(variants["k"]?.contains("\u{212A}") == true)

    for (letter, scalars) in variants.sorted(by: { $0.key < $1.key }) {
      for pattern in [String(letter), String(letter).uppercased()] {
        for optimized in [true, false] {
          var regex = try Regex("(?i)\(pattern)").matchingSemantics(.unicodeScalar)
          if !optimized {
            precondition(regex._forceAction(.addOptions(.disableOptimizations)))
          }
          for scalar in scalars {
            let subject = String(scalar)
            #expect(
              try regex.wholeMatch(in: subject) != nil,
              """
              /(?i)\(pattern)/ should match U+\(String(scalar.value, radix: 16, uppercase: true)) \
              under scalar semantics (optimized: \(optimized))
              """)
          }
          // And nothing else near it: no other ASCII scalar, and a few
          // non-ASCII lookalikes that do not case-fold to this letter.
          for other in ["j", "l", "J", "L", "\u{17F}", "\u{130}", "\u{131}"]
          where !scalars.contains(other.unicodeScalars.first!) {
            #expect(try regex.wholeMatch(in: other) == nil)
          }
        }
      }
    }
  }

  @available(SwiftStdlib 5.7, *)
  @Test func optimizedAndUnoptimizedAgree() throws {
    for (ascii, scalar) in Self.asciiEquivalentScalars {
      let subject = "xx\(scalar)yy"
      for pattern in [String(ascii), "\(ascii)+", "xx\(ascii)yy"] {
        for level in [RegexSemanticLevel.graphemeCluster, .unicodeScalar] {
          var regex = try Regex(pattern).matchingSemantics(level)
          let optimized = try regex.firstMatch(in: subject)
          precondition(regex._forceAction(.addOptions(.disableOptimizations)))
          let unoptimized = try regex.firstMatch(in: subject)
          #expect(
            optimized.map { subject[$0.range] }
              == unoptimized.map { subject[$0.range] },
            """
            /\(pattern)/ diverges at \(level) for \
            U+\(String(scalar.value, radix: 16, uppercase: true))
            """)
        }
      }
    }
  }

  /// Classes that compile to ASCII bitsets, in matches and quantifications,
  /// must match the same non-ASCII equivalents as the general path does.
  @available(SwiftStdlib 5.7, *)
  @Test func bitsetsAgreeWithUnoptimized() throws {
    let patterns = [
      "[K]", "[;]", "[`]", "[A-Z]", "[^K]", "[^;]", "[^`]", "[a-z]", "[kK]",
      "[K]+", "[;]+", "[`]+", "[A-Z]+", "[^K]+", "[kK]*", "[K]{2}", "[K]{1,3}",
      "[K]+y", "[A-Z]*y", "[^K]{2}", "x[K]y", "x[;]+y", "[K;`]+",
      "[K]+?y", "[K]*?y", "[J-L]+", "[:-<]+", "[_-a]+", "[[K]]+", "[K[;]]+",
      "[K\\u{e9}]", "[K\\u{e9}]+", "(?:[K]|a)+", "([K])+y", "([K]+)y",
      "(?:[K]+|;)+", "[K]+$", "^[K]+",
      "(?i)k", "(?i)K", "(?i)[k]", "(?i)[K]+", "(?i)k+", "(?i)k*y", "(?i)k{2}",
      "(?i)[a-z]+", "(?i)[^k]+", "(?i)[k;]+", "(?i);+", "(?i)[J-L]+",
      "(?i)[^K]{2}", "(?i:[k])+y", "(?-i)[K]+", "(?i)[a-z]{2,3}",
      // Not equivalent to anything ASCII, though they fold to ASCII letters
      "(?i)[s]+", "(?i)s+", "(?i)[i]+", "(?i)i+", "[sS]+",
    ]
    let subjects = [
      "xx;yy", "xx\u{37E}yy", "xxKyy", "xx\u{212A}yy", "xx`yy", "xx\u{1FEF}yy",
      "K\u{212A}K\u{212A}", "k\u{212A}", "k\u{212A}y", ";\u{37E}`\u{1FEF}y",
      "a\u{212A}\u{301}b", "\u{212A}\u{301}", "\u{212A}\u{212A}\u{212A}y",
      "x\u{37E}\u{37E}y", "\u{e9}\u{212A}", "s\u{17F}S", "i\u{130}\u{131}I",
      "K\u{212A}", "\u{212A}", "\u{212A}\u{212A}y\u{212A}",
      "k\u{37E}K\u{1FEF}k",
    ]

    func allMatches(of regex: Regex<AnyRegexOutput>) -> [[Substring]] {
      subjects.map { subject in
        subject.matches(of: regex).map { subject[$0.range] }
      }
    }

    for pattern in patterns {
      for level in [RegexSemanticLevel.graphemeCluster, .unicodeScalar] {
        var regex = try Regex(pattern).matchingSemantics(level)
        let optimized = allMatches(of: regex)
        precondition(regex._forceAction(.addOptions(.disableOptimizations)))
        let unoptimized = allMatches(of: regex)

        for (subject, (opt, unopt)) in zip(subjects, zip(optimized, unoptimized))
        where opt != unopt {
          let scalars = subject.unicodeScalars
            .map { "U+" + String($0.value, radix: 16, uppercase: true) }
          Issue.record("""
            /\(pattern)/ diverges at \(level) on \(scalars): \
            optimized \(opt), unoptimized \(unopt)
            """)
        }
      }
    }
  }
}
