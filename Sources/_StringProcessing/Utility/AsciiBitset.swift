//===----------------------------------------------------------------------===//
//
// This source file is part of the Swift.org open source project
//
// Copyright (c) 2021-2022 Apple Inc. and the Swift project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
//
//===----------------------------------------------------------------------===//

// TODO: Probably refactor out of DSLTree
extension DSLTree.CustomCharacterClass {
  internal struct AsciiBitset {
    let isInverted: Bool
    var a: UInt64 = 0
    var b: UInt64 = 0

    /// The non-ASCII scalars that this bitset also matches, as a mask of
    /// `NonASCIIAlias` bits.
    ///
    /// A few non-ASCII scalars compare equal to ASCII ones, either by
    /// canonical equivalence or by case-insensitive comparison, so a class
    /// containing the ASCII scalar matches them too. See
    /// `addingNonASCIIAliases(forMemberWritten:isRange:canonicalEquivalence:isCaseInsensitive:)`.
    private var nonASCIIAliases: UInt8 = 0

    /// Non-ASCII scalars that can match an ASCII bitset member.
    private enum NonASCIIAlias: UInt8 {
      /// U+037E GREEK QUESTION MARK, canonically equivalent to `;`.
      case greekQuestionMark = 1
      /// U+212A KELVIN SIGN, canonically equivalent to `K` and case-equivalent
      /// to `k`.
      case kelvinSign = 2
      /// U+1FEF GREEK VARIA, canonically equivalent to `` ` ``.
      case greekVaria = 4

      init?(_ scalar: Unicode.Scalar) {
        switch scalar.value {
        case 0x037E: self = .greekQuestionMark
        case 0x212A: self = .kelvinSign
        case 0x1FEF: self = .greekVaria
        default: return nil
        }
      }
    }

    init(isInverted: Bool) {
      self.isInverted = isInverted
    }

    init(_ val: UInt8, _ isInverted: Bool, _ isCaseInsensitive: Bool) {
      self.isInverted = isInverted
      add(val, isCaseInsensitive)
    }

    init(low: UInt8, high: UInt8, isInverted: Bool, isCaseInsensitive: Bool) {
      self.isInverted = isInverted
      for val in low...high {
        add(val, isCaseInsensitive)
      }
    }

    internal init(
      a: UInt64,
      b: UInt64,
      isInverted: Bool
    ) {
      self.isInverted = isInverted
      self.a = a
      self.b = b
    }

    /// Returns this bitset, additionally matching the non-ASCII scalars that
    /// are equal to a class member written as the ASCII scalars in `written`,
    /// under the given matching options.
    ///
    /// - Under canonical equivalence, a scalar matches a member that contains
    ///   its ASCII equivalent.
    /// - When case-insensitive, U+212A KELVIN SIGN matches a single-scalar
    ///   member `k` or `K`, since its lowercase form is `k`, and a range that
    ///   contains `k`.
    internal func addingNonASCIIAliases(
      forMemberWritten written: ClosedRange<UInt8>,
      isRange: Bool,
      canonicalEquivalence: Bool,
      isCaseInsensitive: Bool
    ) -> AsciiBitset {
      func contains(_ scalar: Unicode.Scalar) -> Bool {
        written.contains(UInt8(ascii: scalar))
      }

      var result = self
      if canonicalEquivalence {
        if contains(";") { result.nonASCIIAliases |= NonASCIIAlias.greekQuestionMark.rawValue }
        if contains("K") { result.nonASCIIAliases |= NonASCIIAlias.kelvinSign.rawValue }
        if contains("`") { result.nonASCIIAliases |= NonASCIIAlias.greekVaria.rawValue }
      }
      if isCaseInsensitive, contains("k") || (!isRange && contains("K")) {
        result.nonASCIIAliases |= NonASCIIAlias.kelvinSign.rawValue
      }
      return result
    }

    private func _matchesNonASCIIAlias(_ scalar: Unicode.Scalar) -> Bool {
      guard nonASCIIAliases != 0,
            let alias = NonASCIIAlias(scalar)
      else { return false }
      return nonASCIIAliases & alias.rawValue != 0
    }

    internal mutating func add(_ val: UInt8, _ isCaseInsensitive: Bool) {
      setBit(val)
      if isCaseInsensitive {
        switch val {
          case 65...90: setBit(val + 32)
          case 97...122: setBit(val - 32)
          default: break
        }
      }
    }

    internal mutating func setBit(_ val: UInt8) {
      if val < 64 {
        a = a | 1 << val
      } else {
        b = b | 1 << (val - 64)
      }
    }

    private func _matchesWithoutInversionCheck(_ val: UInt8) -> Bool {
      if val < 64 {
        return (a >> val) & 1 == 1
      } else {
        return (b >> (val - 64)) & 1 == 1
      }
    }

    internal func matches(_ byte: UInt8) -> Bool {
      guard byte < 128 else { return isInverted }
      return _matchesWithoutInversionCheck(byte) == !isInverted
    }

    internal func matches(_ char: Character) -> Bool {
      let matched: Bool
      if let val = char._singleScalarAsciiValue {
        matched = _matchesWithoutInversionCheck(val)
      } else if nonASCIIAliases != 0,
                let scalar = char._singleScalar {
        matched = _matchesNonASCIIAlias(scalar)
      } else {
        matched = false
      }

      if isInverted {
        return !matched
      }
      return matched
    }

    internal func matches(_ scalar: Unicode.Scalar) -> Bool {
      let matched: Bool
      if scalar.isASCII {
        let val = UInt8(ascii: scalar)
        matched = _matchesWithoutInversionCheck(val)
      } else {
        matched = _matchesNonASCIIAlias(scalar)
      }

      if isInverted {
        return !matched
      }
      return matched
    }

    /// Joins another bitset from a Member of the same CustomCharacterClass
    internal func union(_ other: AsciiBitset) -> AsciiBitset {
      precondition(self.isInverted == other.isInverted)
      var result = AsciiBitset(
        a: self.a | other.a,
        b: self.b | other.b,
        isInverted: self.isInverted
      )
      result.nonASCIIAliases = self.nonASCIIAliases | other.nonASCIIAliases
      return result
    }
  }
}
