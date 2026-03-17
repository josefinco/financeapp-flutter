import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:moneta/core/services/pending_phone_notifier.dart';

class MockSecureStorage extends Mock implements FlutterSecureStorage {}

void main() {
  late MockSecureStorage mockStorage;
  late PendingPhoneNotifier notifier;

  setUp(() {
    mockStorage = MockSecureStorage();
    notifier = PendingPhoneNotifier(storage: mockStorage);
  });

  group('init()', () {
    test('sets pendingPhone when stored phone is valid and not expired', () async {
      final expiry = DateTime.now().add(const Duration(days: 3)).toIso8601String();
      when(() => mockStorage.read(key: 'pending_phone'))
          .thenAnswer((_) async => '11912345678');
      when(() => mockStorage.read(key: 'pending_phone_expiry'))
          .thenAnswer((_) async => expiry);

      await notifier.init();

      expect(notifier.pendingPhone, '11912345678');
    });

    test('clears pendingPhone and storage when TTL is expired', () async {
      final expiry = DateTime.now()
          .subtract(const Duration(days: 1))
          .toIso8601String();
      when(() => mockStorage.read(key: 'pending_phone'))
          .thenAnswer((_) async => '11912345678');
      when(() => mockStorage.read(key: 'pending_phone_expiry'))
          .thenAnswer((_) async => expiry);
      when(() => mockStorage.delete(key: 'pending_phone'))
          .thenAnswer((_) async {});
      when(() => mockStorage.delete(key: 'pending_phone_expiry'))
          .thenAnswer((_) async {});

      await notifier.init();

      expect(notifier.pendingPhone, isNull);
      verify(() => mockStorage.delete(key: 'pending_phone')).called(1);
      verify(() => mockStorage.delete(key: 'pending_phone_expiry')).called(1);
    });

    test('leaves pendingPhone null when nothing is stored', () async {
      when(() => mockStorage.read(key: any(named: 'key')))
          .thenAnswer((_) async => null);

      await notifier.init();

      expect(notifier.pendingPhone, isNull);
    });
  });

  group('savePending()', () {
    test('writes phone and expiry to secure storage and updates cached value',
        () async {
      when(() => mockStorage.write(
              key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((_) async {});

      await notifier.savePending('11912345678');

      expect(notifier.pendingPhone, '11912345678');
      verify(() => mockStorage.write(
          key: 'pending_phone', value: '11912345678')).called(1);
      verify(() => mockStorage.write(
          key: 'pending_phone_expiry',
          value: any(named: 'value'))).called(1);
    });
  });

  group('clearPending()', () {
    test('deletes both keys from secure storage and nulls cached value',
        () async {
      when(() => mockStorage.delete(key: any(named: 'key')))
          .thenAnswer((_) async {});
      // seed a value first
      when(() => mockStorage.write(
              key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((_) async {});
      await notifier.savePending('11912345678');

      await notifier.clearPending();

      expect(notifier.pendingPhone, isNull);
      verify(() => mockStorage.delete(key: 'pending_phone')).called(1);
      verify(() => mockStorage.delete(key: 'pending_phone_expiry')).called(1);
    });
  });

  group('notifyListeners()', () {
    test('savePending calls notifyListeners', () async {
      int callCount = 0;
      notifier.addListener(() => callCount++);
      when(() => mockStorage.write(
              key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((_) async {});

      await notifier.savePending('11912345678');

      expect(callCount, greaterThan(0));
    });

    test('clearPending calls notifyListeners', () async {
      int callCount = 0;
      when(() => mockStorage.delete(key: any(named: 'key')))
          .thenAnswer((_) async {});
      when(() => mockStorage.write(
              key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((_) async {});
      await notifier.savePending('11912345678');
      notifier.addListener(() => callCount++);

      await notifier.clearPending();

      expect(callCount, greaterThan(0));
    });
  });
}
