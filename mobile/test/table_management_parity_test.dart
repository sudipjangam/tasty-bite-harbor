import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swadeshi_pos/features/tables/data/table_management_service.dart';
import 'package:swadeshi_pos/features/tables/models/table_model.dart';
import 'package:swadeshi_pos/features/tables/presentation/widgets/qr_codes_tab_view.dart';
import 'package:swadeshi_pos/features/tables/presentation/widgets/reservations_tab_view.dart';
import 'package:swadeshi_pos/features/tables/presentation/widgets/table_booking_dialog.dart';
import 'package:swadeshi_pos/features/tables/presentation/widgets/table_card_tile.dart';

Widget _wrap(Widget child, {double width = 360}) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(width: width, child: child),
      ),
    ),
  );
}

void main() {
  final sampleTables = [
    const RestaurantTable(
      id: 't1',
      restaurantId: 'r1',
      name: 'Jalpari',
      capacity: 6,
      status: 'available',
    ),
    const RestaurantTable(
      id: 't2',
      restaurantId: 'r1',
      name: 'T1 Kranti',
      capacity: 4,
      status: 'seated',
      guestCount: 3,
    ),
    const RestaurantTable(
      id: 't3',
      restaurantId: 'r1',
      name: 'T2 Shanti',
      capacity: 6,
      status: 'billed',
    ),
  ];

  group('TableManagementService pure helpers', () {
    test('computeFloorStats calculates occupancy and guests', () {
      final stats = TableManagementService.computeFloorStats(sampleTables);
      expect(stats.totalTables, 3);
      expect(stats.availableTables, 1);
      expect(stats.occupiedTables, 2);
      expect(stats.billedTables, 1);
      expect(stats.totalCapacity, 16);
      expect(stats.currentGuests, 3);
      expect(stats.occupancyRate, 67);
    });

    test('filterReservations filters by status and date', () {
      final now = DateTime(2026, 12, 26);
      final list = [
        const TableReservationModel(
          id: 'res1',
          restaurantId: 'r1',
          tableId: 't1',
          tableName: 'Jalpari',
          tableCapacity: 6,
          customerName: 'Sudip',
          partySize: 4,
          reservationDate: '2026-12-26',
          reservationTime: '20:00:00',
          status: 'seated',
        ),
        const TableReservationModel(
          id: 'res2',
          restaurantId: 'r1',
          tableId: 't2',
          tableName: 'T1 Kranti',
          tableCapacity: 4,
          customerName: 'Aarav',
          partySize: 2,
          reservationDate: '2026-12-28',
          reservationTime: '19:30:00',
          status: 'confirmed',
        ),
        const TableReservationModel(
          id: 'res3',
          restaurantId: 'r1',
          tableId: 't2',
          tableName: 'T1 Kranti',
          tableCapacity: 4,
          customerName: 'Past',
          partySize: 2,
          reservationDate: '2026-07-25',
          reservationTime: '19:30:00',
          status: 'completed',
        ),
      ];

      expect(
        TableManagementService.filterReservations(
          list,
          statusFilter: 'seated',
          dateFilter: 'all',
          now: now,
        ).map((e) => e.id),
        ['res1'],
      );
      expect(
        TableManagementService.filterReservations(
          list,
          statusFilter: 'all',
          dateFilter: 'today',
          now: now,
        ).map((e) => e.id),
        ['res1'],
      );
      expect(
        TableManagementService.filterReservations(
          list,
          statusFilter: 'all',
          dateFilter: 'upcoming',
          now: now,
        ).map((e) => e.id),
        ['res1', 'res2'],
      );
    });

    test('computeStandUrls appends ?src=qr and ?src=nfc cleanly', () {
      const qr = TableQrCodeModel(
        id: 'q1',
        restaurantId: 'r1',
        entityType: 'table',
        entityId: 't1',
        qrCodeData: '{"entityName":"T1 Kranti"}',
        qrCodeUrl: 'https://swadeshisolutions.co.in/qr/nashik/T1%20Kranti?old=1',
      );
      final urls = TableManagementService.computeStandUrls(
        qr: qr,
        entityName: 'T1 Kranti',
        restaurantSlug: 'nashik',
        restaurantId: 'r1',
      );
      expect(urls.qrUrl,
          'https://swadeshisolutions.co.in/qr/nashik/T1%20Kranti?src=qr');
      expect(urls.nfcUrl,
          'https://swadeshisolutions.co.in/qr/nashik/T1%20Kranti?src=nfc');
    });

    test('parseActiveOrderItems parses string and map entries', () {
      final items = TableManagementService.parseActiveOrderItems({
        'status': 'ready',
        'items': [
          '2x Paneer Tikka @199',
          {'id': 'm1', 'name': 'Lassi', 'quantity': 3, 'price': 79},
        ],
      });
      expect(items.length, 2);
      expect(items[0].name, 'Paneer Tikka');
      expect(items[0].quantity, 2);
      expect(items[0].price, 199);
      expect(items[0].status, 'ready');
      expect(items[1].name, 'Lassi');
      expect(items[1].lineTotal, 237);
    });
  });

  group('TableCardTile', () {
    testWidgets('shows Reserve only when available and zero overflow on 360px',
        (tester) async {
      var reserveTapped = false;
      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              TableCardTile(
                table: sampleTables[0],
                onEdit: () {},
                onDelete: () {},
                onReserve: () => reserveTapped = true,
              ),
              const SizedBox(height: 12),
              TableCardTile(
                table: sampleTables[1],
                onEdit: () {},
                onDelete: () {},
                onReserve: () {},
              ),
            ],
          ),
        ),
      );

      expect(find.text('Jalpari'), findsOneWidget);
      expect(find.text('AVAILABLE'), findsOneWidget);
      expect(find.text('Capacity: 6'), findsOneWidget);
      expect(find.text('SEATED'), findsOneWidget);
      // Reserve button exists only on available table
      expect(find.bySemanticsLabel('Reserve Jalpari'), findsOneWidget);
      expect(find.bySemanticsLabel('Reserve T1 Kranti'), findsNothing);

      await tester.tap(find.bySemanticsLabel('Reserve Jalpari'));
      expect(reserveTapped, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('TableBookingDialog', () {
    testWidgets('keeps Confirm Booking disabled until guest name is entered',
        (tester) async {
      String? submittedName;
      await tester.pumpWidget(
        _wrap(
          TableBookingDialog(
            tables: sampleTables,
            defaultTableId: 't1',
            onSubmit: ({
              required tableId,
              required customerName,
              customerPhone,
              required partySize,
              required reservationDate,
              required reservationTime,
              specialRequests,
            }) async {
              submittedName = customerName;
            },
          ),
          width: 400,
        ),
      );

      expect(find.text('New Table Dining Booking'), findsOneWidget);
      final btn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Confirm Booking'),
      );
      expect(btn.onPressed, isNull);

      await tester.enterText(
        find.widgetWithText(TextField, 'e.g. John Doe'),
        'Sudip Jangam',
      );
      await tester.pump();

      final btnEnabled = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Confirm Booking'),
      );
      expect(btnEnabled.onPressed, isNotNull);

      await tester.tap(find.text('Confirm Booking'));
      await tester.pumpAndSettle();
      expect(submittedName, 'Sudip Jangam');
    });
  });

  group('ReservationsTabView', () {
    testWidgets('shows Complete action for seated reservation', (tester) async {
      String? updatedStatus;
      await tester.pumpWidget(
        _wrap(
          ReservationsTabView(
            reservations: const [
              TableReservationModel(
                id: 'r-1',
                restaurantId: 'rest-1',
                tableId: 't2',
                tableName: 'T1 Kranti',
                tableCapacity: 4,
                customerName: 'Sudip Jangam',
                customerPhone: '8308903224',
                partySize: 4,
                reservationDate: '2026-07-25',
                reservationTime: '20:00:00',
                status: 'seated',
              ),
            ],
            onUpdateStatus: (id, status) async {
              updatedStatus = status;
            },
            onDelete: (_) async {},
          ),
        ),
      );

      expect(find.text('Sudip Jangam'), findsOneWidget);
      expect(find.text('SEATED'), findsOneWidget);
      expect(find.text('Table: T1 Kranti'), findsOneWidget);
      expect(find.text('8308903224'), findsOneWidget);

      await tester.tap(find.text('Complete'));
      await tester.pump();
      expect(updatedStatus, 'completed');
    });
  });

  group('QrCodesTabView', () {
    testWidgets('renders 2x2 KPIs and active vs pending table cards',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          QrCodesTabView(
            tables: sampleTables.take(2).toList(),
            qrCodes: const [
              TableQrCodeModel(
                id: 'q1',
                restaurantId: 'r1',
                entityType: 'table',
                entityId: 't2',
                qrCodeData: '{"entityName":"T1 Kranti"}',
                qrCodeUrl: 'https://swadeshisolutions.co.in/qr/nashik/T1%20Kranti',
                isActive: true,
                qrScanCount: 7,
                nfcTapCount: 3,
              ),
            ],
            restaurantId: 'r1',
            restaurantSlug: 'nashik',
            restaurantName: 'Chef 11',
            onGenerateOne: (_) async {},
            onGenerateAll: () async {},
          ),
          width: 390,
        ),
      );

      expect(find.text('QR & NFC Stand Management'), findsOneWidget);
      expect(find.text('1 pending setup'), findsOneWidget);
      expect(find.text('Total QR Scans'), findsOneWidget);
      expect(find.text('Total NFC Taps'), findsOneWidget);
      expect(find.text('Generate QR & NFC'), findsOneWidget); // Jalpari
      expect(find.text('Active'), findsOneWidget); // T1 Kranti
      expect(find.text('Copy NFC'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
