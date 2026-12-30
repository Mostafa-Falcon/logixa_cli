/// Semantic version parsing and constraint checks.
///
/// The CLI only needs the subset of `pub_semver` behaviour that appears in
/// `pubspec.yaml` `environment:` blocks: exact versions, `^` ranges, and
/// comparison operators (`>=`, `>`, `<=`, `<`). Anything more complex is
/// treated as "unknown" instead of silently guessed.
library;

// ToolVersion is immutable by contract; the equality lint fires only because
// the class does not carry the package:meta @immutable annotation, which would
// add a dependency for a single marker.
// ignore_for_file: avoid_equals_and_hash_code_on_mutable_classes

/// A parsed semantic version (`major.minor.patch` with optional pre-release).
class ToolVersion implements Comparable<ToolVersion> {
  /// Creates a semantic version.
  const ToolVersion(this.major, this.minor, this.patch, {this.preRelease});

  /// Parses `3.14.2` or `3.14.2-beta.1`; returns `null` when not parseable.
  static ToolVersion? tryParse(String raw) {
    final match = RegExp(
      r'^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$',
    ).firstMatch(raw.trim());
    if (match == null) return null;
    return ToolVersion(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      preRelease: match.group(4),
    );
  }

  /// Major version.
  final int major;

  /// Minor version.
  final int minor;

  /// Patch version.
  final int patch;

  /// Pre-release suffix, if any (`beta.1`).
  final String? preRelease;

  /// Whether this version is lower than [other] per SemVer precedence.
  bool isAtLeast(ToolVersion other) => compareTo(other) >= 0;

  /// Whether this version is lower than [other].
  bool isLowerThan(ToolVersion other) => compareTo(other) < 0;

  @override
  int compareTo(ToolVersion other) {
    final core = _compareCore(other);
    if (core != 0) return core;
    final mine = preRelease;
    final theirs = other.preRelease;
    if (mine == null && theirs == null) return 0;
    // A pre-release has lower precedence than the matching normal release.
    if (mine == null) return 1;
    if (theirs == null) return -1;
    // SemVer 2.0.0 §11.4: identifiers are compared dot by dot; numeric
    // identifiers numerically (with leading zeros ignored), alphanumeric ones
    // lexically, and a numeric identifier always has lower precedence than an
    // alphanumeric one. A shorter list has lower precedence when all compared
    // identifiers are equal.
    final mineParts = mine.split('.');
    final theirsParts = theirs.split('.');
    final length = mineParts.length < theirsParts.length
        ? mineParts.length
        : theirsParts.length;
    for (var i = 0; i < length; i++) {
      final comparison = _compareIdentifier(mineParts[i], theirsParts[i]);
      if (comparison != 0) return comparison;
    }
    return mineParts.length.compareTo(theirsParts.length);
  }

  @override
  String toString() =>
      '$major.$minor.$patch${preRelease == null ? '' : '-$preRelease'}';

  /// Value equality: two versions with the same precedence are equal
  /// (build metadata, when present, does not affect precedence).
  @override
  bool operator ==(Object other) =>
      other is ToolVersion && compareTo(other) == 0;

  /// Hash code consistent with [==]: identifiers are normalized through
  /// their numeric value so `beta.01` and `beta.1` hash alike.
  @override
  int get hashCode {
    final parts = preRelease?.split('.');
    final normalized = parts
        ?.map((part) {
          final numeric = _parseNumericIdentifier(part);
          return numeric == null ? part : numeric.toString();
        })
        .join('.');
    return Object.hash(major, minor, patch, normalized);
  }

  static int _compareIdentifier(String a, String b) {
    final aNumeric = _parseNumericIdentifier(a);
    final bNumeric = _parseNumericIdentifier(b);
    if (aNumeric != null && bNumeric != null) {
      return aNumeric.compareTo(bNumeric);
    }
    if (aNumeric != null) return -1;
    if (bNumeric != null) return 1;
    return a.compareTo(b);
  }

  /// Parses a purely numeric SemVer identifier.
  ///
  /// `int.tryParse` alone would also accept a leading `+` or `-` (e.g. `+1`
  /// or `-1`), which are not numeric identifiers per SemVer 2.0.0 §9.
  static int? _parseNumericIdentifier(String identifier) {
    if (identifier.isEmpty) return null;
    for (var i = 0; i < identifier.length; i++) {
      final codeUnit = identifier.codeUnitAt(i);
      if (codeUnit < 0x30 || codeUnit > 0x39) return null;
    }
    return int.tryParse(identifier);
  }

  int _compareCore(ToolVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }
}

/// A parsed `pubspec.yaml` environment constraint.
sealed class VersionConstraint {
  /// Creates a constraint.
  const VersionConstraint();

  /// Parses a constraint expression from a `pubspec.yaml` `environment:` block.
  ///
  /// Supports `^x.y.z`, `>=x.y.z`, `>x.y.z`, `<=x.y.z`, `<x.y.z`, exact `x.y.z`,
  /// and space-separated intersections (`>=3.13.0 <4.0.0`). Returns a
  /// [AnyVersion] for an empty expression and [UnsupportedConstraint] when the
  /// expression cannot be understood.
  static VersionConstraint parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const AnyVersion();

    final parts = trimmed.split(RegExp(r'\s+'));
    final constraints = <VersionConstraint>[];
    for (final part in parts) {
      final parsed = _parseSingle(part);
      if (parsed == null) return UnsupportedConstraint(raw);
      constraints.add(parsed);
    }
    if (constraints.length == 1) return constraints.single;
    return IntersectionConstraint(constraints);
  }

  static VersionConstraint? _parseSingle(String token) {
    if (token.startsWith('^')) {
      final version = ToolVersion.tryParse(token.substring(1));
      if (version == null) return null;
      return CaretConstraint(version);
    }
    for (final prefix in const ['>=', '>', '<=', '<']) {
      if (token.startsWith(prefix)) {
        final version = ToolVersion.tryParse(token.substring(prefix.length));
        if (version == null) return null;
        return ComparisonConstraint(prefix, version);
      }
    }
    final exact = ToolVersion.tryParse(token);
    return exact == null ? null : ComparisonConstraint('==', exact);
  }

  /// Whether [version] satisfies this constraint.
  bool allows(ToolVersion version);
}

/// The empty constraint, satisfied by every version.
class AnyVersion extends VersionConstraint {
  /// Creates the empty constraint.
  const AnyVersion();

  @override
  bool allows(ToolVersion version) => true;
}

/// A constraint the CLI cannot interpret; it never silently allows anything.
class UnsupportedConstraint extends VersionConstraint {
  /// Creates an unsupported constraint wrapping the raw expression.
  const UnsupportedConstraint(this.raw);

  /// The raw expression that was not understood.
  final String raw;

  @override
  bool allows(ToolVersion version) => false;
}

/// `^x.y.z`: compatible with the given version up to the next breaking change.
class CaretConstraint extends VersionConstraint {
  /// Creates a caret constraint.
  const CaretConstraint(this.minimum);

  /// The minimum allowed version.
  final ToolVersion minimum;

  @override
  bool allows(ToolVersion version) {
    if (version.isLowerThan(minimum)) return false;
    // Pub caret semantics: `^x.y.z` means `>=x.y.z <(x+1).0.0` for x >= 1.
    // For 0.x.y the upper bound is the next minor instead: `^0.2.3` is
    // `>=0.2.3 <0.3.0`.
    if (minimum.major == 0) {
      if (minimum.minor == 0) {
        // `^0.0.z` only allows the same patch: `^0.0.3` is `<0.0.4`.
        return version.major == 0 &&
            version.minor == 0 &&
            version.patch == minimum.patch;
      }
      return version.major == 0 && version.minor == minimum.minor;
    }
    return version.major == minimum.major;
  }
}

/// A comparison constraint such as `>=3.13.0` or `<4.0.0`.
class ComparisonConstraint extends VersionConstraint {
  /// Creates a comparison constraint with an operator and a version.
  const ComparisonConstraint(this.operator, this.version);

  /// One of `>=`, `>`, `<=`, `<`, `==`.
  final String operator;

  /// The version the operator is applied to.
  final ToolVersion version;

  @override
  bool allows(ToolVersion candidate) {
    final comparison = candidate.compareTo(version);
    return switch (operator) {
      '>=' => comparison >= 0,
      '>' => comparison > 0,
      '<=' => comparison <= 0,
      '<' => comparison < 0,
      '==' => comparison == 0,
      _ => false,
    };
  }
}

/// All [constraints] must hold.
class IntersectionConstraint extends VersionConstraint {
  /// Creates an intersection of [constraints].
  const IntersectionConstraint(this.constraints);

  /// The individual constraints that must all be satisfied.
  final List<VersionConstraint> constraints;

  @override
  bool allows(ToolVersion version) =>
      constraints.every((constraint) => constraint.allows(version));
}
