import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:swadeshi_pos/core/offline/connectivity_service.dart';
import 'package:swadeshi_pos/core/offline/offline_sync_manager.dart';
import 'package:swadeshi_pos/core/services/table_shift_service.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ConnectivityService().isOnline.value = false;
    await OfflineSyncManager().init();
  });

  group('TableShiftService', () {
    test('formats table labels and detects auto placeholders safely', () {
      expect(TableShiftService.formatTableLabel('1'), equals('Table 1'));
      expect(TableShiftService.formatTableLabel('Table 4'), equals('Table 4'));
      expect(TableShiftService.isAutoTableLabel('Table 1', '1'), isTrue);
      expect(TableShiftService.isAutoTableLabel('1', 'Table 1'), isTrue);
      expect(TableShiftService.isAutoTableLabel('Asha', 'Table 1'), isFalse);
      expect(TableShiftService.buildShiftedSource('4', 'qr'), equals('qr'));
      expect(
        TableShiftService.buildShiftedSource('4', 'QSR-Table 1'),
        equals('QSR-Table 4'),
      );
      expect(
        TableShiftService.appendShiftNote('No onion', 'Table 1', 'shift', 'AC'),
        equals('No onion\n[Shifted from Table 1 (AC)]'),
      );
    });

    test('queues table_shift write and updates snapshots + mirrors offline',
        () async {
      final sync = OfflineSyncManager();
      await sync.saveSnapshot('restaurant_tables', 'rest-1', [
        {'id': 't1', 'name': 'Table 1', 'status': 'occupied'},
        {'id': 't3', 'name': 'Table 3', 'status': 'available'},
      ]);
      await sync.upsertLocalMirror('kitchen_orders', 'rest-1', {
        'id': 'ko-1',
        'table_number': 'Table 1',
        'source': 'QSR-Table 1',
      });

      final res = await TableShiftService.shiftTable(
        restaurantId: 'rest-1',
        fromTable: const ShiftableTableInfo(
          id: 't1',
          name: 'Table 1',
          capacity: 4,
          status: 'occupied',
          kitchenOrderId: 'ko-1',
        ),
        toTable: const ShiftableTableInfo(
          id: 't3',
          name: 'Table 3',
          capacity: 4,
          status: 'available',
        ),
        mode: 'shift',
        vacatedStatus: 'dirty',
        reason: 'AC',
      );

      expect(res.success, isTrue);
      expect(res.offlineQueued, isTrue);
      expect(sync.pendingCount.value, greaterThanOrEqualTo(1));

      final tables = await sync.loadSnapshot('restaurant_tables', 'rest-1');
      final t1 = tables.firstWhere((t) => t['id'] == 't1');
      final t3 = tables.firstWhere((t) => t['id'] == 't3');
      expect(t1['status'], equals('dirty'));
      expect(t3['status'], equals('occupied'));

      final mirrors = await sync.loadLocalMirrors('kitchen_orders', 'rest-1');
      expect(mirrors.first['table_number'], equals('Table 3'));
      expect(mirrors.first['source'], equals('QSR-Table 3'));
    });
  });
}
