import 'db.dart';
import 'store.dart';
import 'util.dart';

class ReportTable {
  final String title;
  final List<String> headers;
  final List<List<String>> rows;
  final List<String> notes;
  ReportTable(this.title, this.headers, this.rows, {this.notes = const []});
}

class DateRange {
  final DateTime from, to; // inclusive
  const DateRange(this.from, this.to);
  bool has(String? s) {
    final d = parseDate(s);
    return d != null && !d.isBefore(from) && !d.isAfter(to);
  }

  String get label => '${fmtDate(dateStr(from))} to ${fmtDate(dateStr(to))}';
}

String _n(num v) => v % 1 == 0 ? '${v.toInt()}' : v.toStringAsFixed(1);
String d(Rec x, String k) => x.s(k).isEmpty ? '' : fmtDate(x.s(k));

/// The reports of the requirements document. Every figure is calculated from the recorded data, not typed in.
const reportNames = ['Alumni by batch', 'Alumni by city', 'Event participation', 'Donations received', 'Pledges pending', 'Mentoring activity', 'Follow-ups due'];

Future<ReportTable> buildReport(String name, DateRange r) async {
  switch (name) {
    case 'Alumni by batch':
      final as_ = await Store.list(tAlumnus);
      final by = <String, int>{};
      for (final x in as_) {
        final k = x.s('batch').isEmpty ? '(none)' : x.s('batch');
        by[k] = (by[k] ?? 0) + 1;
      }
      final rows = [for (final e in by.entries) [e.key, '${e.value}']];
      rows.sort((a, b) => a[0].compareTo(b[0]));
      return ReportTable(name, ['Batch', 'Alumni'], rows, notes: ['All alumni records']);
    case 'Alumni by city':
      final as_ = await Store.list(tAlumnus);
      final by = <String, int>{};
      for (final x in as_) {
        final k = x.s('city').isEmpty ? '(none)' : x.s('city');
        by[k] = (by[k] ?? 0) + 1;
      }
      final rows = [for (final e in by.entries) [e.key, '${e.value}']];
      rows.sort((a, b) => int.parse(b[1]).compareTo(int.parse(a[1])));
      return ReportTable(name, ['City', 'Alumni'], rows, notes: ['All alumni records']);
    case 'Event participation':
      final evs = [for (final x in await Store.list(tEvent)) if (r.has(x.s('date'))) x];
      final regs = await Store.list(tRegistration);
      final rows = [for (final e in evs) [e.s('name'), fmtDate(e.s('date')), '${regs.where((x) => x.s('eventId') == e.id && x.s('status') != 'Cancelled').length}', '${regs.where((x) => x.s('eventId') == e.id && x.s('status') == 'Attended').length}']];
      return ReportTable(name, ['Event', 'Date', 'Registered', 'Attended'], rows, notes: [r.label]);
    case 'Donations received':
      final rows = [for (final x in await Store.sorted(tDonation)) if (r.has(x.s('date')) && (x.s('status') == 'Received')) [x.s('no'), d(x, 'date'), x.s('donorName'), x.s('purpose'), x.s('mode'), money(num_(x, 'amount'))]];
      return ReportTable(name, ['Receipt', 'Date', 'Donor', 'Purpose', 'Mode', 'Amount'], rows, notes: []);
    case 'Pledges pending':
      final rows = [for (final x in await Store.sorted(tDonation)) if (r.has(x.s('pledgeDue')) && (x.s('status') == 'Pledged')) [x.s('donorName'), x.s('purpose'), money(num_(x, 'amount')), d(x, 'pledgeDue'), donationAlert(x) == 3 ? 'Yes' : '']];
      return ReportTable(name, ['Donor', 'Purpose', 'Amount', 'Due', 'Overdue'], rows, notes: ['Pledges not yet received.']);
    case 'Mentoring activity':
      final os_ = [for (final x in await Store.list(tOpportunity)) if (x.s('closing').isEmpty || r.has(x.s('closing'))) x];
      final apps = await Store.list(tApplication);
      final rows = [for (final o in os_) [o.s('kind'), o.s('title'), o.s('company'), o.s('status'), '${apps.where((a) => a.s('opportunityId') == o.id).length}']];
      return ReportTable(name, ['Type', 'Title', 'Company', 'Status', 'Applications'], rows, notes: [r.label]);
    case 'Follow-ups due':
      final rows = [for (final x in await Store.sorted(tAlumnus)) if (r.has(x.s('followUpDate')) && (x.s('followUpDate').isNotEmpty && x.s('status') != 'Inactive')) [x.s('name'), x.s('batch'), d(x, 'followUpDate'), x.s('followUpNote')]];
      return ReportTable(name, ['Alumnus', 'Batch', 'Follow-up', 'Note'], rows, notes: []);
  }
  return ReportTable(name, ['Report'], const [], notes: ['Unknown report']);
}
