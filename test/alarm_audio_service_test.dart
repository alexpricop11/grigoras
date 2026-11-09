import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:grigoras/services/alarm_audio_service.dart';

class FakeAlarmPlayer {
  final events = <String>[];
  final errors = <Object>[];
  bool playing = false;
  bool failStart = false, failStop = false, failOnce = false;
  Completer<void>? startGate, startEntered;

  late final service = AlarmAudioService(
    startLoop: () async {
      events.add('start');
      if (startEntered != null && !startEntered!.isCompleted) {
        startEntered!.complete();
      }
      await startGate?.future;
      if (failStart) throw StateError('start failed');
      playing = true;
    },
    stop: () async {
      events.add('stop');
      if (failStop) throw StateError('stop failed');
      playing = false;
    },
    playOnce: () async {
      events.add('once');
      if (failOnce) throw StateError('notification failed');
    },
    onError: errors.add,
  );
}

void main() {
  test(
    'A queue head starts once and repeated updates do not restart the loop',
    () async {
      final player = FakeAlarmPlayer();
      final audio = player.service;
      addTearDown(audio.dispose);
      audio.sync('first', enabled: true);
      await audio.settled;
      expect(player.events, ['start']);
      expect(player.playing, true);
      for (var i = 0; i < 10; i++) {
        audio.sync('first', enabled: true);
      }
      await audio.settled;
      expect(player.events, ['start']);
      audio.sync('second', enabled: true);
      await audio.settled;
      expect(player.events, ['start', 'start']);
    },
  );

  test('Muting or dismissing stops audio; reenabling a pending head starts it again', () async {
    final player = FakeAlarmPlayer();
    final audio = player.service;
    addTearDown(audio.dispose);
    audio.sync('pending', enabled: false);
    await audio.settled;
    expect(player.events, isEmpty);
    audio.sync('pending', enabled: true);
    await audio.settled;
    expect(player.playing, true);
    audio.sync('pending', enabled: false);
    await audio.settled;
    expect(player.playing, false);
    expect(player.events, ['start', 'stop']);
    audio.sync('pending', enabled: true);
    await audio.settled;
    expect(player.playing, true);
    audio.sync(null, enabled: true);
    await audio.settled;
    expect(player.playing, false);
    expect(player.events, ['start', 'stop', 'start', 'stop']);
    audio.sync(null, enabled: true);
    await audio.settled;
    expect(player.events.last, 'stop');
    expect(player.events.length, 4);
  });

  test('A slow in-flight start is followed by stop after dismissal', () async {
    final player = FakeAlarmPlayer()
      ..startGate = Completer<void>()
      ..startEntered = Completer<void>();
    final audio = player.service;
    addTearDown(audio.dispose);
    audio.sync('pending', enabled: true);
    await player.startEntered!.future;
    audio.sync(null, enabled: true);
    expect(player.playing, false);
    player.startGate!.complete();
    await audio.settled;
    expect(player.events, ['start', 'stop']);
    expect(
      player.playing,
      false,
      reason: 'Dismissal wins even when native playback starts slowly.',
    );
  });

  test('Only the latest queued head is started when updates arrive before playback', () async {
    final player = FakeAlarmPlayer();
    final audio = player.service;
    addTearDown(audio.dispose);
    audio.sync('stale', enabled: true);
    audio.sync('current', enabled: true);
    await audio.settled;
    expect(player.events, ['start']);
    audio.sync('current', enabled: true);
    await audio.settled;
    expect(player.events, ['start']);
  });

  test(
    'Dispose suppresses queued starts and subsequent playback requests',
    () async {
      final player = FakeAlarmPlayer();
      final audio = player.service;
      audio.sync('pending', enabled: true);
      await audio.dispose();
      expect(player.events, ['stop']);
      audio.sync('late', enabled: true);
      audio.notification();
      await audio.settled;
      expect(player.events, ['stop']);
      await audio.dispose();
      expect(player.events, ['stop'], reason: 'Dispose is idempotent.');
    },
  );

  test('Dispose waits for a slow start and guarantees a final stop', () async {
    final player = FakeAlarmPlayer()
      ..startGate = Completer<void>()
      ..startEntered = Completer<void>();
    final audio = player.service;
    audio.sync('pending', enabled: true);
    await player.startEntered!.future;
    final disposing = audio.dispose();
    player.startGate!.complete();
    await disposing;
    expect(player.events, ['start', 'stop']);
    expect(player.playing, false);
    audio.notification();
    audio.sync('other', enabled: true);
    await audio.settled;
    expect(player.events, ['start', 'stop']);
  });

  test('Focus notifications neither interrupt active alarms nor play after an alarm becomes pending', () async {
    final player = FakeAlarmPlayer();
    final audio = player.service;
    addTearDown(audio.dispose);
    audio.notification();
    audio.sync('alarm', enabled: true);
    await audio.settled;
    expect(player.events, [
      'start',
    ], reason: 'An alarm queued before the notification plays takes priority.');
    audio.notification();
    await audio.settled;
    expect(player.events, ['start']);
    expect(player.playing, true);
    audio.sync(null, enabled: true);
    audio.notification();
    await audio.settled;
    expect(player.events, ['start', 'stop', 'once']);
    expect(player.playing, false);
  });

  test(
    'Playback errors are reported without poisoning later queue operations',
    () async {
      final player = FakeAlarmPlayer()..failStart = true;
      final audio = player.service;
      addTearDown(audio.dispose);
      audio.sync('failed', enabled: true);
      await audio.settled;
      expect(player.errors, hasLength(1));
      expect(player.playing, false);
      player.failStart = false;
      audio.sync('next', enabled: true);
      await audio.settled;
      expect(player.playing, true);
      player.failStop = true;
      audio.sync(null, enabled: true);
      await audio.settled;
      expect(player.errors, hasLength(2));
      player.failStop = false;
      player.failOnce = true;
      audio.notification();
      await audio.settled;
      expect(player.errors, hasLength(3));
      player.failOnce = false;
      audio.notification();
      await audio.settled;
      expect(player.events.last, 'once');
      audio.sync('recovered', enabled: true);
      await audio.settled;
      audio.sync(null, enabled: true);
      await audio.settled;
      expect(player.playing, false);
      expect(player.errors, hasLength(3));
    },
  );
}
