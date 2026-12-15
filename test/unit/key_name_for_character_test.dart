import 'package:flutter_test/flutter_test.dart';
import 'package:totalmote/services/generic_tv_service.dart';

void main() {
  group('GenericTVService.keyNameForCharacter', () {
    test('letters map to the lowercase key_code pattern', () {
      expect(GenericTVService.keyNameForCharacter('a'), 'key_code:a');
      expect(GenericTVService.keyNameForCharacter('Z'), 'key_code:z');
    });

    test('digits map to their key_code', () {
      expect(GenericTVService.keyNameForCharacter('0'), 'key_code:0');
      expect(GenericTVService.keyNameForCharacter('9'), 'key_code:9');
    });

    test('punctuation maps to the named keys', () {
      expect(GenericTVService.keyNameForCharacter(' '), 'space');
      expect(GenericTVService.keyNameForCharacter('.'), 'period');
      expect(GenericTVService.keyNameForCharacter('-'), 'dash');
    });

    test('characters no remote key can produce are skipped', () {
      expect(GenericTVService.keyNameForCharacter('ñ'), isNull);
      expect(GenericTVService.keyNameForCharacter('€'), isNull);
    });
  });
}
