import 'package:logixa_cli/logixa_cli.dart';
import 'package:test/test.dart';

void main() {
  group('ToolVersion', () {
    test('parses plain and pre-release versions', () {
      final plain = ToolVersion.tryParse('3.14.2')!;
      expect(plain.major, 3);
      expect(plain.minor, 14);
      expect(plain.patch, 2);
      expect(plain.preRelease, isNull);

      final beta = ToolVersion.tryParse('3.14.2-beta.1')!;
      expect(beta.preRelease, 'beta.1');
      expect(ToolVersion.tryParse('not-a-version'), isNull);
    });

    test('orders versions by precedence', () {
      expect(
        ToolVersion.tryParse('3.14.0')!
            .compareTo(ToolVersion.tryParse('3.14.0')!),
        0,
      );
      expect(
        ToolVersion.tryParse('3.15.0')!
            .compareTo(ToolVersion.tryParse('3.14.9')!),
        greaterThan(0),
      );
      // Pre-release sorts before the matching release.
      expect(
        ToolVersion.tryParse('3.14.2-beta.1')!
            .compareTo(ToolVersion.tryParse('3.14.2')!),
        lessThan(0),
      );
    });
  });

  group('VersionConstraint', () {
    test('caret allows the same major and minor band', () {
      final constraint = VersionConstraint.parse('^3.13.0');
      expect(constraint.allows(ToolVersion.tryParse('3.13.0')!), isTrue);
      expect(constraint.allows(ToolVersion.tryParse('3.14.2')!), isTrue);
      expect(constraint.allows(ToolVersion.tryParse('3.12.9')!), isFalse);
      expect(constraint.allows(ToolVersion.tryParse('4.0.0')!), isFalse);
      expect(constraint.allows(ToolVersion.tryParse('3.12.9')!), isFalse);
    });

    test('comparison operators behave as expected', () {
      expect(
        VersionConstraint.parse('>=3.47.0')
            .allows(ToolVersion.tryParse('3.50.2')!),
        isTrue,
      );
      expect(
        VersionConstraint.parse('>=3.47.0')
            .allows(ToolVersion.tryParse('3.46.0')!),
        isFalse,
      );
      expect(
        VersionConstraint.parse('<4.0.0')
            .allows(ToolVersion.tryParse('4.0.0')!),
        isFalse,
      );
      expect(
        VersionConstraint.parse('<=4.0.0')
            .allows(ToolVersion.tryParse('4.0.0')!),
        isTrue,
      );
      expect(
        VersionConstraint.parse('1.3.8').allows(ToolVersion.tryParse('1.3.8')!),
        isTrue,
      );
    });

    test('intersection requires every part to hold', () {
      final constraint = VersionConstraint.parse('>=3.13.0 <4.0.0');
      expect(constraint.allows(ToolVersion.tryParse('3.14.2')!), isTrue);
      expect(constraint.allows(ToolVersion.tryParse('3.12.0')!), isFalse);
      expect(constraint.allows(ToolVersion.tryParse('4.0.0')!), isFalse);
    });

    test('empty expression allows everything', () {
      expect(
        VersionConstraint.parse('').allows(ToolVersion.tryParse('0.0.1')!),
        isTrue,
      );
    });
  });
}
