import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/reports/domain/hotel_report.dart';
import 'package:gestia/features/reports/presentation/hotel_report_tab.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  DateTime d(int day) => DateTime.utc(2026, 12, day);

  testWidgets('affiche occupation, ADR, RevPAR et canaux', (tester) async {
    final report = HotelReportBuilder.build(
      from: d(10),
      to: d(12),
      rooms: [
        HotelReportRoom(id: 'a', createdAt: d(1)),
        HotelReportRoom(id: 'b', createdAt: d(1)),
      ],
      stays: [
        HotelReportStay(
          id: '1',
          period: StayPeriod(d(10), d(12)),
          status: ReservationStatus.checkedIn,
          source: ReservationSource.bookingCom,
          nightlyRateXaf: 20000,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: GestiaTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(child: HotelReportView(report: report)),
        ),
      ),
    );
    expect(find.text('50 %'), findsOneWidget);
    expect(find.text('Booking.com'), findsOneWidget);
    expect(find.text('Taux d’occupation'), findsOneWidget);
    expect(find.text('RevPAR'), findsOneWidget);
  });
}
