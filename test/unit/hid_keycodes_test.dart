import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/services/hid_keycodes.dart';

void main() {
  group('keyForCharacter', () {
    test('maps lowercase letters to the keyboard page', () {
      expect(keyForCharacter('a'), const HidKey(0x04));
      expect(keyForCharacter('z'), const HidKey(0x1d));
    });

    test('maps digits, with 0 after 9 as on a real keyboard', () {
      expect(keyForCharacter('1'), const HidKey(0x1e));
      expect(keyForCharacter('9'), const HidKey(0x26));
      expect(keyForCharacter('0'), const HidKey(0x27));
    });

    test('an uppercase letter is the same key with shift', () {
      final upper = keyForCharacter('A')!;
      expect(upper.usage, keyForCharacter('a')!.usage);
      expect(upper.needsShift, isTrue);
      expect(keyForCharacter('a')!.needsShift, isFalse);
    });

    test('punctuation that needs shift reports the unshifted key', () {
      expect(keyForCharacter('?'), keyForCharacter('/')!.shifted);
      expect(keyForCharacter(':'), keyForCharacter(';')!.shifted);
      expect(keyForCharacter('_'), keyForCharacter('-')!.shifted);
    });

    test('space and plain punctuation need no modifier', () {
      expect(keyForCharacter(' '), const HidKey(0x2c));
      expect(keyForCharacter('.')!.needsShift, isFalse);
      expect(keyForCharacter('-')!.needsShift, isFalse);
    });

    test('accents fold to the base letter, keeping case', () {
      // A generic HID keyboard reports US codes, so there is no key that
      // produces 'ñ'. Searching for 'nino' finds what 'niño' would.
      expect(keyForCharacter('ñ'), keyForCharacter('n'));
      expect(keyForCharacter('á'), keyForCharacter('a'));
      expect(keyForCharacter('Ñ'), keyForCharacter('N'));
      expect(keyForCharacter('Ñ')!.needsShift, isTrue);
    });

    test('returns null for characters no US key produces', () {
      expect(keyForCharacter('€'), isNull);
      expect(keyForCharacter('😀'), isNull);
      expect(keyForCharacter(''), isNull);
    });
  });

  group('keysForText', () {
    test('produces one key per character, in order', () {
      final keys = keysForText('casa');
      expect(keys, [
        keyForCharacter('c'),
        keyForCharacter('a'),
        keyForCharacter('s'),
        keyForCharacter('a'),
      ]);
    });

    test('keeps shift only on the characters that need it', () {
      final keys = keysForText('aA');
      expect(keys.first.needsShift, isFalse);
      expect(keys.last.needsShift, isTrue);
    });

    test('silently drops what cannot be typed rather than failing', () {
      // Dropping beats refusing the whole string: the user still gets a
      // search for everything that was typeable.
      expect(keysForText('a€b'), [keyForCharacter('a'), keyForCharacter('b')]);
      expect(keysForText('€'), isEmpty);
      expect(keysForText(''), isEmpty);
    });

    test('handles a realistic search phrase', () {
      expect(keysForText('El Padrino 2').length, 'El Padrino 2'.length);
    });
  });

  group('named keys', () {
    test('are the standard usage codes', () {
      expect(hidKeyEnter.usage, 0x28);
      expect(hidKeyBackspace.usage, 0x2a);
      expect(hidKeyUp.usage, 0x52);
      expect(hidKeyDown.usage, 0x51);
    });
  });
}

extension on HidKey {
  HidKey get shifted => HidKey(usage, modifiers: modifiers | hidModifierShift);
}
