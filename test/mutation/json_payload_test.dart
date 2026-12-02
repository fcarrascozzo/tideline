import 'package:test/test.dart';

import 'package:tideline/src/mutation/json_payload.dart';

class _Opaque {}

void main() {
  group('freezeJsonMap', () {
    test('keeps the structure equal in value', () {
      final source = <String, Object?>{
        'id': 'op-1',
        'cargas': [
          {
            'tipo': 'CargaConteiner',
            'lacres': ['L1', 'L2'],
          },
          {'tipo': 'CargaSolta', 'volumes': 36},
        ],
        'extras': {
          'tags': [
            'a',
            {'ativo': false},
          ],
        },
      };

      expect(freezeJsonMap(source), source);
    });

    test('accepts null, bool, int, double and String values', () {
      final source = <String, Object?>{
        'nothing': null,
        'flag': false,
        'zero': 0,
        'price': 14850.75,
        'text': 'x',
      };

      expect(freezeJsonMap(source), source);
    });

    test('makes every level unmodifiable', () {
      final frozen = freezeJsonMap({
        'list': [1],
        'map': {'k': 1},
      });

      expect(() => frozen['new'] = 1, throwsUnsupportedError);
      expect(
        () => (frozen['list']! as List<Object?>).add(2),
        throwsUnsupportedError,
      );
      expect(
        () => (frozen['map']! as Map<String, Object?>)['x'] = 1,
        throwsUnsupportedError,
      );
    });

    test('is not affected by later changes to the source', () {
      final list = <Object?>['a'];
      final map = <String, Object?>{'k': 1};

      final frozen = freezeJsonMap({'list': list, 'map': map});
      list.add('b');
      map['k'] = 2;

      expect(frozen, {
        'list': ['a'],
        'map': {'k': 1},
      });
    });

    test('rejects values that JSON cannot carry', () {
      final invalid = <Object>[
        DateTime.utc(2026),
        Uri.parse('https://example.com'),
        {'a'},
        _Opaque(),
      ];

      for (final value in invalid) {
        expect(
          () => freezeJsonMap({'value': value}),
          throwsArgumentError,
          reason: '${value.runtimeType}',
        );
      }
    });

    test('rejects a map key that is not a String', () {
      expect(
        () => freezeJsonMap({
          'a': {1: 'x'},
        }),
        throwsArgumentError,
      );
    });

    test('rejects NaN and infinity', () {
      expect(() => freezeJsonMap({'n': double.nan}), throwsArgumentError);
      expect(() => freezeJsonMap({'n': double.infinity}), throwsArgumentError);
    });

    test('rejects nesting that is too deep or loops back on itself', () {
      final loop = <Object?>[];
      loop.add(loop);
      expect(() => freezeJsonMap({'a': loop}), throwsArgumentError);

      Object? deep = 'end';
      for (var i = 0; i < 150; i++) {
        deep = [deep];
      }
      expect(() => freezeJsonMap({'a': deep}), throwsArgumentError);
    });

    test('says where the invalid value is', () {
      expect(
        () => freezeJsonMap({
          'cargas': [
            <String, Object?>{},
            {'data': DateTime.utc(2026)},
          ],
        }),
        throwsA(
          isA<ArgumentError>().having(
            (e) => '$e',
            'message',
            contains('cargas[1].data'),
          ),
        ),
      );
    });
  });
}
