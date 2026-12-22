import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:twince_alarm/services/backup_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const alarmsChannel = MethodChannel('com.twince.alarm/alarms');
  const backupChannel = MethodChannel('com.twince.alarm/backup');
  final alarm = <String, Object?>{
    'id': 7,
    'hour': 6,
    'minute': 30,
    'label': 'Wake',
    'subtitle': 'Work',
    'enabled': true,
    'vibrate': false,
    'soundUri': 'content://tone/1',
    'repeatDays': [1, 3],
    'weekTags': ['Z'],
  };
  final library = <String, Object?>{
    'weekParityMapping': 2,
    'weekCycle': {'anchorSaturday': '2026-11-07', 'even': true},
    'plans': [
      {
        'sourcePlanId': 'plan1',
        'title': 'Classes',
        'weekMode': 'evenOdd',
        'sourceFormat': 'twince-plan',
        'sourceVersion': 1,
        'exportedAt': '',
        'timezone': '',
        'tasks': [
          {
            'sourceTaskId': 'task1',
            'title': 'Work',
            'description': 'Class',
            'hour': 6,
            'minute': 30,
            'repeatDays': [1, 3],
            'enabled': true,
            'weekAssignments': ['z'],
            'alarmId': 7,
          },
        ],
      },
    ],
  };
  Map<dynamic, dynamic>? restored;
  setUp(() {
    restored = null;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(alarmsChannel, (call) async {
      switch (call.method) {
        case 'getAlarms':
          return [alarm];
        case 'listAlarmSounds':
          return [
            {'name': 'Default alarm', 'uri': ''},
            {'name': 'Bell', 'uri': 'content://tone/1'},
          ];
        case 'loadPlanLibrary':
          return jsonEncode(library);
        case 'loadLastAlarmSound':
          return 'content://tone/1';
        case 'loadFavoriteAlarmSounds':
          return ['content://tone/1'];
      }
      return null;
    });
    messenger.setMockMethodCallHandler(backupChannel, (call) async {
      if (call.method == 'restore') {
        restored = call.arguments as Map;
        return {'exactAlarm': true, 'notifications': true};
      }
      return null;
    });
  });
  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(alarmsChannel, null);
    messenger.setMockMethodCallHandler(backupChannel, null);
  });

  test('exports and resolves all persisted data', () async {
    final service = BackupService();
    final raw = await service.create();
    final data = BackupService.validate(raw);
    expect(data['planLibrary'], library);
    expect((data['alarms'] as List).single['sound'], {
      'uri': 'content://tone/1',
      'name': 'Bell',
    });
    await service.restore(data);
    expect((restored!['alarms'] as List).single, alarm);
    expect(jsonDecode(restored!['planLibrary'] as String), library);
    expect(restored!['lastSound'], 'content://tone/1');
    expect(restored!['favoriteSounds'], ['content://tone/1']);
  });

  test(
    'rejects corrupt, wrong-app, unsupported and dangling references',
    () async {
      final valid = BackupService.validate(await BackupService().create());
      expect(() => BackupService.validate('{'), throwsFormatException);
      for (final change in [
        {'app': 'com.twince'},
        {'schemaVersion': 3},
        {'alarms': []},
        {'createdAt': 'bad'},
      ]) {
        expect(
          () => BackupService.validate(jsonEncode({...valid, ...change})),
          throwsFormatException,
        );
      }
      expect(restored, isNull);
    },
  );

  test(
    'round trips persisted alarms and sound favorites after changes',
    () async {
      var storedAlarms = <Map<String, Object?>>[
        {...alarm, 'label': 'Updated', 'soundUri': 'content://tone/1'},
        {
          ...alarm,
          'id': 8,
          'label': 'Evening',
          'enabled': false,
          'hour': 22,
          'minute': 45,
          'repeatDays': <int>[],
          'weekTags': <String>[],
          'soundUri': '',
        },
      ];
      var storedFavorites = <String>['content://tone/1'];
      var storedLast = 'content://tone/1';
      var storedPlans = jsonEncode(library);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(alarmsChannel, (call) async {
        switch (call.method) {
          case 'getAlarms':
            return storedAlarms;
          case 'listAlarmSounds':
            return [
              {'name': 'Default alarm', 'uri': ''},
              {'name': 'Bell', 'uri': 'content://tone/1'},
            ];
          case 'loadPlanLibrary':
            return storedPlans;
          case 'loadLastAlarmSound':
            return storedLast;
          case 'loadFavoriteAlarmSounds':
            return storedFavorites;
        }
        return null;
      });
      messenger.setMockMethodCallHandler(backupChannel, (call) async {
        if (call.method == 'restore') {
          final args = Map<String, dynamic>.from(call.arguments as Map);
          storedAlarms = (args['alarms'] as List)
              .map((a) => Map<String, Object?>.from(a as Map))
              .toList();
          storedFavorites = List<String>.from(args['favoriteSounds'] as List);
          storedLast = args['lastSound'] as String;
          storedPlans = args['planLibrary'] as String;
          return {'exactAlarm': true};
        }
        return null;
      });
      final service = BackupService();
      var exported = BackupService.validate(await service.create());
      expect((exported['sounds'] as Map)['favorites'], hasLength(1));
      storedFavorites = [];
      exported = BackupService.validate(await service.create());
      expect((exported['sounds'] as Map)['favorites'], isEmpty);
      storedFavorites = ['content://tone/1'];
      exported = BackupService.validate(await service.create());
      final originals = storedAlarms
          .map((a) => Map<String, Object?>.from(a))
          .toList();
      storedAlarms = [];
      storedFavorites = [];
      storedLast = '';
      storedPlans = '';
      await service.restore(exported);
      expect(storedAlarms, originals);
      expect(storedFavorites, ['content://tone/1']);
      expect(storedLast, 'content://tone/1');
      expect(jsonDecode(storedPlans), library);
    },
  );

  test('imports version 1 and skips unavailable favorite sounds', () async {
    final data = BackupService.validate(await BackupService().create());
    data['schemaVersion'] = 1;
    (data['alarms'] as List).single['sound'] = 'Bell';
    data['sounds'] = {
      'last': 'Bell',
      'favorites': ['Bell', 'Missing', 'Bell'],
    };
    final validated = BackupService.validate(jsonEncode(data));
    final result = await BackupService().restore(validated);
    expect(result['missingSounds'], isTrue);
    expect(restored!['favoriteSounds'], ['content://tone/1']);
  });

  test('preserves an unlisted ringtone identifier in the export', () async {
    alarm['soundUri'] = 'content://missing';
    addTearDown(() => alarm['soundUri'] = 'content://tone/1');
    final service = BackupService();
    final data = BackupService.validate(await service.create());
    expect((data['alarms'] as List).single['sound'], {
      'uri': 'content://missing',
      'name': null,
    });
    final result = await service.restore(data);
    expect(result['missingSounds'], isTrue);
    expect((restored!['alarms'] as List).single['soundUri'], '');
  });

  test(
    'does not export empty preferences when reading favorites fails',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(alarmsChannel, (call) async {
        switch (call.method) {
          case 'getAlarms':
            return [alarm];
          case 'listAlarmSounds':
            return [
              {'name': 'Bell', 'uri': 'content://tone/1'},
            ];
          case 'loadPlanLibrary':
            return jsonEncode(library);
          case 'loadLastAlarmSound':
            return '';
          case 'loadFavoriteAlarmSounds':
            throw PlatformException(code: 'storage_error');
        }
        return null;
      });
      await expectLater(
        BackupService().create(),
        throwsA(isA<PlatformException>()),
      );
    },
  );
}
