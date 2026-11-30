// The tests play the native side: they complete style calls with the status
// and message of a MAP_TEXTURE_EVENT_STYLE_RESULT event.
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';
import 'package:mapigrade/src/texture/pending_style_calls.dart';

void main() {
  test('results complete their calls by request id in any order', () async {
    final calls = PendingStyleCalls();
    final (first, firstResult) = calls.add();
    final (second, secondResult) = calls.add();
    final (third, thirdResult) = calls.add();
    calls.complete(third, 0, null);
    calls.complete(second, 0, '{"source":"dem","exaggeration":2}');
    calls.complete(first, 0, '"none"');
    expect(await firstResult, 'none');
    expect(await secondResult, {'source': 'dem', 'exaggeration': 2});
    expect(await thirdResult, isNull);
  });

  test('a rejected call completes with its status and message', () async {
    final calls = PendingStyleCalls();
    final (id, result) = calls.add();
    calls.complete(id, -10, "no layer 'water'");
    await expectLater(
      result,
      throwsA(
        isA<MapTextureStyleException>()
            .having((e) => e.status, 'status', -10)
            .having((e) => e.message, 'message', "no layer 'water'"),
      ),
    );
  });

  test('failAll completes the pending calls with the error', () async {
    final calls = PendingStyleCalls();
    final (done, doneResult) = calls.add();
    final (_, pending) = calls.add();
    calls.complete(done, 0, 'true');
    calls.failAll(StateError('the map was disposed'));
    expect(await doneResult, true);
    await expectLater(pending, throwsA(isA<StateError>()));
  });

  test('a result for an unknown request id is ignored', () {
    final calls = PendingStyleCalls();
    calls.complete(42, 0, '1');
  });
}
