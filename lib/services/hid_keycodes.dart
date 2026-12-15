/// USB HID usage codes for a boot-protocol keyboard.
///
/// A Bluetooth HID keyboard does not send characters, it sends the usage code
/// of a physical key plus a modifier bitmask, exactly as a USB keyboard does.
/// Translating text into those codes is where the subtle bugs live, so it is
/// done here in Dart where it can be unit tested, and the native layer only
/// pushes the resulting bytes onto the wire.
///
/// Codes are from the HID Usage Tables, chapter 10 (Keyboard/Keypad page 0x07)
/// and assume a US layout, which is what TVs expect from a generic keyboard.
library;

/// Modifier bit for either shift key.
const int hidModifierShift = 0x02;

/// One key press: a usage code plus the modifiers held down with it.
class HidKey {
  const HidKey(this.usage, {this.modifiers = 0});

  /// Usage code on the Keyboard/Keypad page.
  final int usage;

  /// Modifier bitmask (bit 1 is shift).
  final int modifiers;

  bool get needsShift => modifiers & hidModifierShift != 0;

  @override
  bool operator ==(Object other) =>
      other is HidKey && other.usage == usage && other.modifiers == modifiers;

  @override
  int get hashCode => Object.hash(usage, modifiers);

  @override
  String toString() =>
      'HidKey(0x${usage.toRadixString(16).padLeft(2, '0')}, mod: $modifiers)';
}

/// Keys that are not produced by typing a character.
const hidKeyEnter = HidKey(0x28);
const hidKeyEscape = HidKey(0x29);
const hidKeyBackspace = HidKey(0x2a);
const hidKeyTab = HidKey(0x2b);
const hidKeyRight = HidKey(0x4f);
const hidKeyLeft = HidKey(0x50);
const hidKeyDown = HidKey(0x51);
const hidKeyUp = HidKey(0x52);

/// Characters reachable without shift, as character -> usage code.
const Map<String, int> _unshifted = {
  'a': 0x04,
  'b': 0x05,
  'c': 0x06,
  'd': 0x07,
  'e': 0x08,
  'f': 0x09,
  'g': 0x0a,
  'h': 0x0b,
  'i': 0x0c,
  'j': 0x0d,
  'k': 0x0e,
  'l': 0x0f,
  'm': 0x10,
  'n': 0x11,
  'o': 0x12,
  'p': 0x13,
  'q': 0x14,
  'r': 0x15,
  's': 0x16,
  't': 0x17,
  'u': 0x18,
  'v': 0x19,
  'w': 0x1a,
  'x': 0x1b,
  'y': 0x1c,
  'z': 0x1d,
  '1': 0x1e,
  '2': 0x1f,
  '3': 0x20,
  '4': 0x21,
  '5': 0x22,
  '6': 0x23,
  '7': 0x24,
  '8': 0x25,
  '9': 0x26,
  '0': 0x27,
  ' ': 0x2c,
  '-': 0x2d,
  '=': 0x2e,
  '[': 0x2f,
  ']': 0x30,
  r'\': 0x31,
  ';': 0x33,
  "'": 0x34,
  '`': 0x35,
  ',': 0x36,
  '.': 0x37,
  '/': 0x38,
};

/// Characters that need shift, as character -> the unshifted character whose
/// key produces them.
const Map<String, String> _shifted = {
  '!': '1',
  '@': '2',
  '#': '3',
  r'$': '4',
  '%': '5',
  '^': '6',
  '&': '7',
  '*': '8',
  '(': '9',
  ')': '0',
  '_': '-',
  '+': '=',
  '{': '[',
  '}': ']',
  '|': r'\',
  ':': ';',
  '"': "'",
  '~': '`',
  '<': ',',
  '>': '.',
  '?': '/',
};

/// Accented characters a Spanish speaker will type, folded to their closest
/// US-layout key. A generic HID keyboard reports US codes, so 'ñ' cannot be
/// sent as itself; search boxes match 'n' well enough, which is better than
/// dropping the character and silently searching for the wrong thing.
const Map<String, String> _folded = {
  'á': 'a',
  'é': 'e',
  'í': 'i',
  'ó': 'o',
  'ú': 'u',
  'ü': 'u',
  'ñ': 'n',
  'à': 'a',
  'è': 'e',
  'ì': 'i',
  'ò': 'o',
  'ù': 'u',
  'ç': 'c',
};

/// The key that types [character], or null when no US-layout key produces it.
///
/// Uppercase letters and the shifted punctuation above come back with the
/// shift modifier set. Accented characters fold to their base letter.
HidKey? keyForCharacter(String character) {
  if (character.isEmpty) return null;

  final lower = character.toLowerCase();

  // An uppercase letter is the same key with shift held.
  if (lower != character && _unshifted.containsKey(lower)) {
    return HidKey(_unshifted[lower]!, modifiers: hidModifierShift);
  }

  final folded = _folded[lower];
  if (folded != null) {
    final usage = _unshifted[folded]!;
    return lower != character
        ? HidKey(usage, modifiers: hidModifierShift)
        : HidKey(usage);
  }

  final unshifted = _unshifted[character];
  if (unshifted != null) return HidKey(unshifted);

  final shiftedFrom = _shifted[character];
  if (shiftedFrom != null) {
    return HidKey(_unshifted[shiftedFrom]!, modifiers: hidModifierShift);
  }

  return null;
}

/// Every key needed to type [text], skipping characters no US key produces.
List<HidKey> keysForText(String text) {
  final keys = <HidKey>[];
  for (final character in text.characters) {
    final key = keyForCharacter(character);
    if (key != null) keys.add(key);
  }
  return keys;
}

extension on String {
  /// Splits into user-perceived characters. Dart strings are UTF-16, so
  /// iterating codeUnits would break anything outside the basic plane.
  Iterable<String> get characters sync* {
    for (final rune in runes) {
      yield String.fromCharCode(rune);
    }
  }
}
