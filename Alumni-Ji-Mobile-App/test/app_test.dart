import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:alumni_ji/core/app_state.dart';
import 'package:alumni_ji/core/db.dart';
import 'package:alumni_ji/core/report_data.dart';
import 'package:alumni_ji/core/store.dart';
import 'package:alumni_ji/core/util.dart';
import 'package:alumni_ji/screens/dashboard.dart';
import 'package:alumni_ji/screens/forms.dart';
import 'package:alumni_ji/screens/notifications_screen.dart';
import 'package:alumni_ji/screens/reports_screen.dart';
import 'package:alumni_ji/ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final ids = <String, String>{};
final samples = <String, Map<String, dynamic>>{
    tAlumnus: {"name": "Kiran Das", "batch": "2012", "course": "B.Com", "city": "Pune", "employer": "Infosys", "mobile": "9777777771", "consent": "No", "status": "Active"},
    tListing: {"name": "Kiran Das", "batch": "2012", "course": "B.Com", "employer": "Infosys", "city": "Pune"},
    tEvent: {"name": "Annual reunion", "date": "2030-02-01", "venue": "Main hall", "fee": 500, "status": "Registration open"},
    tRegistration: {"who": "Kiran Das", "eventName": "Annual reunion", "guests": 1, "status": "Registered"},
    tDonation: {"donorName": "Kiran Das", "kind": "Pledge", "purpose": "Scholarship", "amount": 5000, "date": "2026-11-20", "pledgeDue": "2030-03-01", "status": "Pledged"},
    tOpportunity: {"kind": "Job posting", "title": "Accounts trainee", "company": "Acme", "location": "Pune", "status": "Pending approval"},
    tApplication: {"applicantName": "Kiran Das", "opportunityName": "Accounts trainee", "message": "I have 2 years of experience", "status": "Applied"},
    tAnnouncement: {"title": "Reunion date announced", "kind": "Announcement", "message": "The reunion is on 1 February.", "date": "2026-11-20"},
    tSurvey: {"who": "Kiran Das", "employment": "Employed", "employer": "Infosys", "feedback": "Add more placement drives", "date": "2026-11-20"},
};

Future<void> show(WidgetTester t, Widget w, {Size size = const Size(420, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  await t.runAsync(() async {
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.light), builder: (c, child) => SkyBackground(child: child!), home: KeyedSubtree(key: UniqueKey(), child: w)));
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 100));
    }
  });
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('ji_test');
    await databaseFactory.setDatabasesPath(dir.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => dir.path);
    final a = AppState.instance;
    a.session = {'mobile': '9000000001', 'name': 'Admin One', 'role': 'admin', 'status': 'approved', 'orgId': 'org1', 'local': true};
    a.org = {'id': 'org1', 'name': 'Grace Org', 'code': 'ABCDEFGH'};
    final u = await Store.save(tUnit, data: {'name': 'Main branch'});
    ids[tUnit] = u.id;
    for (final e in samples.entries) {
      final d = {...e.value};
      if (specs[e.key]!.field('unitId') != null) d['unitId'] = u.id;
      ids[e.key] = (await Store.save(e.key, data: d)).id;
    }
  });

  testWidgets('dashboard on a phone and on a wide window', (t) async {
    await show(t, Scaffold(body: DashboardBody(open: (_) {})));
    expect(find.text('At a Glance'), findsOneWidget);
    await show(t, Scaffold(body: DashboardBody(open: (_) {}, showTools: false)), size: const Size(1280, 800));
    expect(find.text('At a Glance'), findsOneWidget);
  });

  testWidgets('every list, detail and form renders', (t) async {
    for (final spec in specs.values) {
      await show(t, EntityListScreen(spec: spec));
      expect(find.byType(RecordRow), findsWidgets, reason: spec.plural);
      await show(t, EntityDetailScreen(id: ids[spec.type]!, spec: spec));
      expect(find.text(spec.title), findsWidgets, reason: spec.title);
      await show(t, EntityEditScreen(spec: spec, id: ids[spec.type]));
      expect(find.byType(TextFormField), findsWidgets, reason: spec.title);
    }
  });

  testWidgets('alerts and reports', (t) async {
    await show(t, const NotificationsScreen());
    await show(t, const ReportsScreen());
    for (final n in reportNames) {
      final r = await t.runAsync(() => buildReport(n, DateRange(DateTime(2000), DateTime(2100))));
      expect(r!.headers, isNotEmpty, reason: n);
    }
  });

  test('alumni: consent directory, pledge alerts and event capacity', () async {
    final a = await Store.save(tAlumnus, data: {'name': 'Dev Rao', 'batch': '2010', 'city': 'Goa', 'mobile': '9777777772', 'consent': 'Yes', 'status': 'Active'});
    var dir = (await Store.list(tListing)).where((l) => l.s('alumnusId') == a.id).toList();
    expect(dir.length, 1);
    expect(dir.first.s('city'), 'Goa');
    expect(dir.first.data.containsKey('email'), false);
    await Store.save(tAlumnus, id: a.id, data: {...a.data, 'consent': 'No'});
    dir = (await Store.list(tListing)).where((l) => l.s('alumnusId') == a.id).toList();
    expect(dir, isEmpty);
    Rec d(Map<String, dynamic> m) => Rec(id: 'd', orgId: '', type: tDonation, data: m, updatedAt: '');
    expect(donationAlert(d({'status': 'Pledged', 'pledgeDue': '2000-01-01'})), 3);
    expect(donationAlert(d({'status': 'Pledged', 'pledgeDue': dateStr(today().add(const Duration(days: 5)))})), 2);
    expect(donationAlert(d({'status': 'Received'})), 1);
    final ev = await Store.save(tEvent, data: {'name': 'Mini meet', 'date': '2030-03-01', 'capacity': 2, 'status': 'Registration open'});
    expect(await registrationBefore({'eventId': ev.id, 'guests': 0, 'alumnusId': a.id}, null), isNotNull);
    expect(await registrationBefore({'eventId': ev.id, 'guests': 5, 'alumnusId': a.id}, null), isNull);
    expect(await donationBefore({'donorName': 'X', 'amount': 0, 'kind': 'Pledge', 'status': 'Pledged'}, null), isNull);
  });
}
