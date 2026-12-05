// Unit tests for ControllerClaim (design D350 of api-conventions).
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/controller_claim.dart';

void main() {
  late ControllerClaim claim;
  late List<StateError> conflicts;

  setUp(() {
    claim = ControllerClaim('one at a time');
    conflicts = [];
  });

  Future<void> endFrame(WidgetTester tester) async {
    SchedulerBinding.instance.scheduleFrame();
    await tester.pump();
  }

  testWidgets('a second claim while the first owner stays active is a '
      'conflict after the frame', (tester) async {
    final first = Object();
    final second = Object();
    expect(claim.claim(first, conflicts.add), isNull);
    expect(claim.claim(second, conflicts.add), same(first));
    expect(claim.owner, same(second));
    expect(conflicts, isEmpty);
    await endFrame(tester);
    expect(conflicts.single.message, 'one at a time');
  });

  testWidgets('a claim before the first owner is deactivated in the same '
      'frame is no conflict', (tester) async {
    final first = Object();
    final second = Object();
    claim.claim(first, conflicts.add);
    claim.claim(second, conflicts.add);
    claim.deactivate(first);
    expect(claim.release(first), isFalse);
    await endFrame(tester);
    expect(conflicts, isEmpty);
    expect(claim.owner, same(second));
  });

  testWidgets('a deactivated owner can be replaced and can claim again', (
    tester,
  ) async {
    final first = Object();
    claim.claim(first, conflicts.add);
    claim.deactivate(first);
    expect(claim.claim(first, conflicts.add), isNull);
    claim.deactivate(first);
    final second = Object();
    expect(claim.claim(second, conflicts.add), same(first));
    await endFrame(tester);
    expect(conflicts, isEmpty);
  });

  testWidgets('a release frees the claim', (tester) async {
    final first = Object();
    claim.claim(first, conflicts.add);
    expect(claim.release(first), isTrue);
    expect(claim.owner, isNull);
    expect(claim.claim(Object(), conflicts.add), isNull);
    await endFrame(tester);
    expect(conflicts, isEmpty);
  });
}
