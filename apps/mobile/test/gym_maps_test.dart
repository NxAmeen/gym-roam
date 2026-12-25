// "Open in Maps" on each gym: a standard Google Maps search link built from the
// gym's name and address, opened by the phone's own map app or browser.
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/gyms/gym_service.dart';
import 'package:gym_mobile/gyms/gyms_screen.dart';
import 'package:gym_mobile/gyms/maps_link.dart';
import 'package:gym_mobile/link_opener.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

const marina = Gym(name: 'Sample Marina', emirate: 'Dubai', address: '1 Example Street');
const corniche = Gym(name: 'Sample Corniche', emirate: 'Abu Dhabi', address: '2 Example Street');

class RecordingOpener implements LinkOpener {
  RecordingOpener({this.opens = true});

  final bool opens;
  final List<Uri> opened = [];

  @override
  Future<bool> open(Uri link) async {
    opened.add(link);
    return opens;
  }
}

Future<void> pumpGyms(
  WidgetTester tester,
  List<Gym> gyms,
  LinkOpener opener, {
  TextDirection direction = TextDirection.ltr,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: Directionality(textDirection: direction, child: child!),
    ),
    home: GymsScreen(gymService: FakeGymService(gyms: gyms), linkOpener: opener),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('gymMapsLink', () {
    test('is a standard https Maps search for the name, address and Emirate', () {
      final link = gymMapsLink(marina);

      expect(link.scheme, 'https');
      expect(link.host, 'www.google.com');
      expect(link.path, '/maps/search/');
      expect(link.queryParameters['api'], '1');
      expect(link.queryParameters['query'], 'Sample Marina, 1 Example Street, Dubai');
    });

    test('encodes characters that would break a link', () {
      const tricky = Gym(name: 'Fit & Co #1', emirate: 'Sharjah', address: 'Street 5 / Unit "B"');
      final link = gymMapsLink(tricky);

      expect(link.queryParameters['query'], 'Fit & Co #1, Street 5 / Unit "B", Sharjah');
      final text = link.toString();
      expect(text, contains('%26'));
      expect(text, contains('%23'));
      expect(text, isNot(contains(' ')));
      expect(text.indexOf('#'), -1);
    });

    test('carries non-English text', () {
      const arabic = Gym(name: 'نادي المرينا', emirate: 'Dubai', address: 'شارع الشيخ زايد');
      final link = gymMapsLink(arabic);

      expect(link.queryParameters['query'], 'نادي المرينا, شارع الشيخ زايد, Dubai');
    });
  });

  group('the button', () {
    testWidgets('each gym has one, and it opens that gym', (tester) async {
      final opener = RecordingOpener();
      await pumpGyms(tester, [marina, corniche], opener);
      // Tall enough for both cards: the list builds only what is near the screen.
      tester.view.physicalSize = const Size(360, 1600);
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextButton, 'Open in Maps'), findsNWidgets(2));

      final second = find.widgetWithText(TextButton, 'Open in Maps').last;
      await tester.ensureVisible(second);
      await tester.pumpAndSettle();
      await tester.tap(second);
      await tester.pumpAndSettle();

      expect(opener.opened, [gymMapsLink(corniche)]);
    });

    testWidgets('says so when no app or browser can open it', (tester) async {
      final opener = RecordingOpener(opens: false);
      await pumpGyms(tester, [marina], opener);

      await tester.tap(find.widgetWithText(TextButton, 'Open in Maps'));
      await tester.pumpAndSettle();

      expect(find.text('Could not open the map.'), findsOneWidget);
    });

    testWidgets('fits a small phone with large text, also right-to-left', (tester) async {
      for (final direction in [TextDirection.ltr, TextDirection.rtl]) {
        await pumpGyms(
          tester,
          const [
            Gym(
              name: 'A Gym With A Very Long Name Indeed',
              emirate: 'Ras Al Khaimah',
              address: 'A very long street address in a very long district',
            ),
          ],
          RecordingOpener(),
          direction: direction,
          textScale: 2,
        );

        expect(tester.takeException(), isNull, reason: '$direction');
        // With large text the header fills the screen, so the list has not built
        // the gym yet. Scroll to it, as a member would.
        final button = find.widgetWithText(TextButton, 'Open in Maps');
        await tester.scrollUntilVisible(
          button,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(button, findsOneWidget, reason: '$direction');
        expect(tester.takeException(), isNull, reason: '$direction after scrolling');
        final box = tester.getRect(button);
        expect(box.left, greaterThanOrEqualTo(0), reason: '$direction');
        expect(box.right, lessThanOrEqualTo(360), reason: '$direction');
      }
    });
  });
}
