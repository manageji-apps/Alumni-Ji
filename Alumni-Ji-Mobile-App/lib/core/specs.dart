import 'package:flutter/material.dart';

import 'app_state.dart';
import 'db.dart';
import 'perms.dart';
import 'store.dart';
import 'util.dart';
import '../widgets.dart';

// ====================================================================== record types
const tUnit = 'unit'; // branch / department: the scope a person is assigned to
const tAlumnus = 'alumnus';
const tListing = 'listing';
const tEvent = 'event';
const tRegistration = 'registration';
const tDonation = 'donation';
const tOpportunity = 'opportunity';
const tApplication = 'application';
const tAnnouncement = 'announcement';
const tSurvey = 'survey';
const tAudit = 'audit';
const tSettings = 'settings';
const entityTypes = {tUnit, tAlumnus, tListing, tEvent, tRegistration, tDonation, tOpportunity, tApplication, tAnnouncement, tSurvey, tAudit, tSettings};
/// Types where the newest write simply wins (no conflict dialog).
const lastWriterWinsTypes = {tAudit, tSettings};
/// Types that must reach a new device before the records that refer to them.
const syncFirstTypes = {tUnit, tAlumnus, tEvent, tOpportunity};

// ====================================================================== field model
enum FT { text, multiline, number, money, date, time, choice, ref, multiref, flag, phone, email }

class Fld {
  final String key, label;
  final FT t;
  final List<String> opts;
  final String? ref; // record type this field points to
  final bool req;
  final String? hint;
  final String? def;
  const Fld(this.key, this.label, this.t, {this.opts = const [], this.ref, this.req = false, this.hint, this.def});
}

/// A one-tap workflow button on a record (Approve, Resolve, Check out ...): sets fields and saves.
class RecAction {
  final String label;
  final IconData icon;
  final Set<String>? roles; // null = anyone who may edit the record
  final bool Function(Rec) visible;
  final Map<String, dynamic> Function(Rec) apply;
  final String? confirm;
  const RecAction(this.label, this.icon, this.visible, this.apply, {this.roles, this.confirm});
}

/// Records of another type that point to this one (replies of a ticket, movements of an item ...), shown on the detail screen.
class ChildDef {
  final String type, refKey, label;
  const ChildDef(this.type, this.refKey, this.label);
}

typedef SpecBefore = Future<Map<String, dynamic>?> Function(Map<String, dynamic> data, Rec? existing);
typedef SpecAfter = Future<void> Function(Rec rec);

/// 0 = none, 1 = fine (green), 2 = soon (orange), 3 = overdue / expired (light red).
Color? alertTint(int level) => switch (level) { 3 => const Color(0xFFFFDADA), 2 => const Color(0xFFFFE8CC), 1 => const Color(0xFFDDF3E1), _ => null };
Color alertColor(int level) => switch (level) { 3 => const Color(0xFFE5484D), 2 => const Color(0xFFF08A24), _ => const Color(0xFF2EA66B) };

class Spec {
  final String type, title, plural;
  final IconData icon;
  final Color color;
  final List<Fld> fields;
  final String Function(Rec) titleOf;
  final String Function(Rec) subtitleOf;
  final String? statusKey; // field shown as a coloured chip
  final String? numberPrefix; // e.g. 'TKT' -> TKT-2026-001 in field `no`
  final String? dateKey; // used to sort
  final bool descending;
  final int Function(Rec)? alert; // colour coding of a row (see alertTint)
  final List<RecAction> actions;
  final List<ChildDef> children;
  final SpecBefore? beforeSave;
  final SpecAfter? afterSave;
  final int? alertRecent; // the Alerts screen only lists records of the last N days (history types)
  final String? privType; // (not used by the generated apps)
  final List<Fld> privFields;
  const Spec({
    required this.type, required this.title, required this.plural, required this.icon, required this.color, required this.fields,
    required this.titleOf, required this.subtitleOf, this.statusKey, this.numberPrefix, this.dateKey, this.descending = false,
    this.alert, this.actions = const [], this.children = const [], this.beforeSave, this.afterSave, this.alertRecent, this.privType, this.privFields = const [],
  });

  Fld? field(String k) {
    for (final f in [...fields, ...privFields]) {
      if (f.key == k) return f;
    }
    return null;
  }
}

String _s(Rec r, String k) => r.s(k);

/// 1234567.5 -> "12,34,567.50" (Indian digit grouping).
String money(num v) {
  final neg = v < 0;
  final parts = v.abs().toStringAsFixed(2).split('.');
  var i = parts[0];
  if (i.length > 3) {
    final last3 = i.substring(i.length - 3);
    var rest = i.substring(0, i.length - 3);
    final g = <String>[];
    while (rest.length > 2) {
      g.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) g.insert(0, rest);
    i = '${g.join(',')},$last3';
  }
  return '${neg ? '-' : ''}$i.${parts[1]}';
}

/// Colour of a status chip.
Color statusColor(String s) {
  const green = {'Active', 'Approved', 'Completed', 'Resolved', 'Closed', 'Done', 'Present', 'Received', 'Valid', 'Delivered', 'Paid', 'Available', 'Verified', 'Passed', 'Fixed'};
  const orange = {'Pending', 'Planned', 'Requested', 'Submitted', 'New', 'Open', 'In progress', 'In Progress', 'On hold', 'On Hold', 'Assigned', 'Waiting', 'Late', 'Half day', 'Draft', 'Scheduled', 'Due soon', 'Low stock'};
  const red = {'Rejected', 'Cancelled', 'Inactive', 'Absent', 'Overdue', 'Expired', 'Breached', 'Urgent', 'Failed', 'Out of stock', 'Suspended'};
  if (green.contains(s)) return const Color(0xFF2E9E5B);
  if (orange.contains(s)) return const Color(0xFFE08A00);
  if (red.contains(s)) return const Color(0xFFD64545);
  return const Color(0xFF3F7FEA);
}

double num_(Rec r, String k) => double.tryParse(r.s(k)) ?? 0;
String _joinNonEmpty(Iterable<String> a, [String sep = ' · ']) => a.where((x) => x.trim().isNotEmpty).join(sep);
int daysTo(String? date) {
  final d = parseDate(date);
  return d == null ? 99999 : d.difference(today()).inDays;
}
/// Light red when the date has passed, orange when it is within [soon] days, green otherwise (0 when there is no date).
int dateAlert(String? date, [int soon = 10]) {
  if (date == null || date.isEmpty) return 0;
  final n = daysTo(date);
  return n < 0 ? 3 : (n <= soon ? 2 : 1);
}

// ====================================================================== choices
const personStatuses = ['Active', 'Inactive'];
const yesNo = ['Yes', 'No'];
const eventStatuses = ['Planned', 'Registration open', 'Completed', 'Cancelled'];
const regStatuses = ['Registered', 'Attended', 'Cancelled'];
const donationKinds = ['Donation', 'Pledge'];
const purposes = ['General fund', 'Scholarship', 'Building / infrastructure', 'Event sponsorship', 'Library / lab', 'Other'];
const modes = ['Cash', 'UPI', 'Bank transfer', 'Cheque', 'Online', 'Other'];
const donationStatuses = ['Pledged', 'Received', 'Cancelled'];
const oppKinds = ['Mentor offer', 'Job posting'];
const oppStatuses = ['Pending approval', 'Open', 'Closed', 'Rejected'];
const appStatuses = ['Applied', 'Shortlisted', 'Selected', 'Declined'];
const announceKinds = ['Announcement', 'Newsletter', 'Birthday wishes'];
const employment = ['Employed', 'Self-employed', 'Studying', 'Seeking a job', 'Other'];

final specUnit = Spec(
  type: tUnit, title: 'Campus', plural: 'Campuses', icon: Icons.apartment_rounded, color: const Color(0xFF8B6CF0),
  fields: const [
    Fld('name', 'Name', FT.text, req: true),
    Fld('code', 'Code', FT.text),
    Fld('address', 'Address / location', FT.multiline),
    Fld('head', 'Head / in-charge', FT.text),
  ],
  titleOf: (r) => _s(r, 'name'), subtitleOf: (r) => _joinNonEmpty([_s(r, 'code'), _s(r, 'head')]),
);

final specAlumnus = Spec(
  type: tAlumnus, title: 'Alumnus', plural: 'Alumni', icon: Icons.school_rounded, color: const Color(0xFF2F6AE0),
  fields: [
    Fld('name', 'Name', FT.text, req: true),
    Fld('batch', 'Batch (year passed out)', FT.text, req: true),
    Fld('course', 'Course', FT.text),
    Fld('employer', 'Current employer', FT.text),
    Fld('designation', 'Designation', FT.text),
    Fld('city', 'City', FT.text),
    Fld('mobile', 'Mobile (used to log in)', FT.phone),
    Fld('email', 'E-mail', FT.text),
    Fld('birthday', 'Birthday', FT.date),
    Fld('consent', 'Share name, batch, employer and city in the alumni directory', FT.choice, opts: yesNo, def: 'No'),
    Fld('followUpDate', 'Follow-up date', FT.date),
    Fld('followUpNote', 'Follow-up note', FT.text),
    Fld('status', 'Status', FT.choice, opts: personStatuses, def: 'Active'),
    Fld('unitId', 'Campus', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty(['Batch ${r.s('batch')}', r.s('course'), r.s('city'), r.s('employer')]),
  statusKey: 'status',
  alert: (r) => alumnusAlert(r),
  beforeSave: alumnusBefore,
  afterSave: alumnusAfter,
  children: [ChildDef(tDonation, 'alumnusId', 'Donations and pledges'), ChildDef(tRegistration, 'alumnusId', 'Event registrations')],
);

final specListing = Spec(
  type: tListing, title: 'Directory entry', plural: 'Alumni directory', icon: Icons.contacts_rounded, color: const Color(0xFF2EA66B),
  fields: [
    Fld('name', 'Name', FT.text, req: true),
    Fld('batch', 'Batch', FT.text),
    Fld('course', 'Course', FT.text),
    Fld('employer', 'Employer', FT.text),
    Fld('city', 'City', FT.text),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty(['Batch ${r.s('batch')}', r.s('course'), r.s('employer'), r.s('city')]),
  
);

final specEvent = Spec(
  type: tEvent, title: 'Event', plural: 'Events and reunions', icon: Icons.celebration_rounded, color: const Color(0xFFF0668F),
  fields: [
    Fld('name', 'Event', FT.text, req: true),
    Fld('date', 'Date', FT.date, req: true),
    Fld('venue', 'Venue', FT.text),
    Fld('description', 'Details', FT.multiline),
    Fld('fee', 'Fee per person', FT.number),
    Fld('capacity', 'Capacity', FT.number),
    Fld('status', 'Status', FT.choice, opts: eventStatuses, def: 'Planned'),
    Fld('unitId', 'Campus', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => r.s('name'),
  subtitleOf: (r) => _joinNonEmpty([fmtDate(r.s('date')), r.s('venue'), r.s('status')]),
  statusKey: 'status',
  dateKey: 'date',
  descending: true,
  alert: (r) => r.s('status') == 'Completed' || r.s('status') == 'Cancelled' ? 0 : dateAlert(r.s('date'), 10),
  children: [ChildDef(tRegistration, 'eventId', 'Registrations')],
);

final specRegistration = Spec(
  type: tRegistration, title: 'Registration', plural: 'Event registrations', icon: Icons.how_to_reg_rounded, color: const Color(0xFF8B6CF0),
  fields: [
    Fld('eventId', 'Event', FT.ref, ref: tEvent, req: true),
    Fld('alumnusId', 'Alumnus', FT.ref, ref: tAlumnus),
    Fld('guests', 'Guests coming', FT.number, def: '0'),
    Fld('status', 'Status', FT.choice, opts: regStatuses, def: 'Registered'),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('alumnusName').isEmpty ? r.s('who') : r.s('alumnusName'), r.s('eventName')], ' - '),
  subtitleOf: (r) => _joinNonEmpty([r.s('guests') == '0' || r.s('guests').isEmpty ? '' : '+${r.s('guests')} guest(s)', r.s('status')]),
  statusKey: 'status',
  beforeSave: registrationBefore,
  actions: [
      RecAction('Mark attended', Icons.task_alt, (r) => r.s('status') == 'Registered', (r) => {'status': 'Attended'}, roles: {'org_admin', 'coordinator'}, ),
    ],
);

final specDonation = Spec(
  type: tDonation, title: 'Donation / pledge', plural: 'Donations and pledges', icon: Icons.volunteer_activism_rounded, color: const Color(0xFFF08A24),
  fields: [
    Fld('alumnusId', 'Donor (alumnus)', FT.ref, ref: tAlumnus),
    Fld('donorName', 'Donor name', FT.text, req: true),
    Fld('kind', 'Type', FT.choice, opts: donationKinds, def: 'Pledge'),
    Fld('purpose', 'Purpose', FT.choice, opts: purposes, def: 'General fund'),
    Fld('amount', 'Amount', FT.number, req: true),
    Fld('date', 'Date', FT.date, req: true),
    Fld('pledgeDue', 'Pledge payment due', FT.date),
    Fld('mode', 'Payment mode', FT.choice, opts: modes),
    Fld('status', 'Status', FT.choice, opts: donationStatuses, def: 'Pledged'),
    Fld('unitId', 'Campus', FT.ref, ref: tUnit),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('no'), r.s('donorName')]),
  subtitleOf: (r) => _joinNonEmpty([money(num_(r, 'amount')), r.s('purpose'), r.s('kind') == 'Pledge' && r.s('pledgeDue').isNotEmpty ? 'due ${fmtDate(r.s('pledgeDue'))}' : fmtDate(r.s('date')), r.s('status')]),
  statusKey: 'status',
  numberPrefix: 'RCP',
  dateKey: 'date',
  descending: true,
  alert: (r) => donationAlert(r),
  beforeSave: donationBefore,
  actions: [
      RecAction('Mark received', Icons.paid_rounded, (r) => r.s('status') == 'Pledged', (r) => {'status': 'Received', 'kind': 'Donation', 'date': dateStr(today())}, roles: {'org_admin', 'coordinator'}, confirm: 'Record that this money has been received?', ),
      RecAction('Cancel', Icons.cancel_outlined, (r) => r.s('status') == 'Pledged', (r) => {'status': 'Cancelled'}, roles: {'org_admin', 'coordinator'}, confirm: 'Cancel this pledge?', ),
    ],
);

final specOpportunity = Spec(
  type: tOpportunity, title: 'Mentoring / job', plural: 'Mentoring and jobs', icon: Icons.work_rounded, color: const Color(0xFF2F6AE0),
  fields: [
    Fld('kind', 'Type', FT.choice, opts: oppKinds, req: true, def: 'Job posting'),
    Fld('title', 'Title', FT.text, req: true),
    Fld('company', 'Company / field', FT.text),
    Fld('location', 'Location', FT.text),
    Fld('description', 'Details', FT.multiline),
    Fld('contact', 'Contact', FT.text),
    Fld('closing', 'Closing date', FT.date),
    Fld('status', 'Status', FT.choice, opts: oppStatuses, def: 'Pending approval'),
  ],
  titleOf: (r) => r.s('title'),
  subtitleOf: (r) => _joinNonEmpty([r.s('kind'), r.s('company'), r.s('location'), r.s('status')]),
  statusKey: 'status',
  dateKey: 'closing',
  alert: (r) => r.s('status') == 'Open' ? (r.s('closing').isEmpty ? 1 : dateAlert(r.s('closing'), 5)) : (r.s('status') == 'Pending approval' ? 2 : 0),
  beforeSave: oppBefore,
  children: [ChildDef(tApplication, 'opportunityId', 'Applications')],
);

final specApplication = Spec(
  type: tApplication, title: 'Application', plural: 'Applications', icon: Icons.send_rounded, color: const Color(0xFF2EA66B),
  fields: [
    Fld('opportunityId', 'Opening', FT.ref, ref: tOpportunity, req: true),
    Fld('applicantName', 'Applicant', FT.text),
    Fld('message', 'Message / experience', FT.multiline),
    Fld('status', 'Status', FT.choice, opts: appStatuses, def: 'Applied'),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('applicantName'), r.s('opportunityName')], ' - '),
  subtitleOf: (r) => _joinNonEmpty([r.s('message'), r.s('status')]),
  statusKey: 'status',
  beforeSave: appBefore,
);

final specAnnouncement = Spec(
  type: tAnnouncement, title: 'Announcement', plural: 'Newsletters and announcements', icon: Icons.campaign_rounded, color: const Color(0xFF8B6CF0),
  fields: [
    Fld('title', 'Title', FT.text, req: true),
    Fld('kind', 'Type', FT.choice, opts: announceKinds, def: 'Announcement'),
    Fld('message', 'Message', FT.multiline, req: true),
    Fld('date', 'Date', FT.date),
  ],
  titleOf: (r) => r.s('title'),
  subtitleOf: (r) => _joinNonEmpty([r.s('kind'), fmtDate(r.s('date'))]),
  dateKey: 'date',
  descending: true,
);

final specSurvey = Spec(
  type: tSurvey, title: 'Career update', plural: 'Career updates and feedback', icon: Icons.poll_rounded, color: const Color(0xFFF0668F),
  fields: [
    Fld('alumnusId', 'Alumnus', FT.ref, ref: tAlumnus),
    Fld('employment', 'Current situation', FT.choice, opts: employment),
    Fld('employer', 'Employer / institution', FT.text),
    Fld('feedback', 'Feedback for the institution', FT.multiline),
    Fld('date', 'Date', FT.date),
  ],
  titleOf: (r) => _joinNonEmpty([r.s('alumnusName').isEmpty ? r.s('who') : r.s('alumnusName'), r.s('employment')], ' - '),
  subtitleOf: (r) => _joinNonEmpty([fmtDate(r.s('date')), r.s('employer'), r.s('feedback')]),
  dateKey: 'date',
  descending: true,
  beforeSave: surveyBefore,
);

final Map<String, Spec> specs = {
  tUnit: specUnit,
  tAlumnus: specAlumnus,
  tListing: specListing,
  tEvent: specEvent,
  tRegistration: specRegistration,
  tDonation: specDonation,
  tOpportunity: specOpportunity,
  tApplication: specApplication,
  tAnnouncement: specAnnouncement,
  tSurvey: specSurvey,
};

/// Choices a person may pick (approvals can only be given by the right roles; the spreadsheet script refuses them from anyone else).
List<String> domainOptions(Spec spec, Fld f, Map<String, dynamic> v) {
  if (spec.type == tDonation && f.key == 'status' && !Perms.hasAny({'org_admin', 'coordinator'})) return [for (final o in f.opts) if (o != 'Received') o];
  if (spec.type == tOpportunity && f.key == 'status' && !Perms.hasAny({'org_admin', 'coordinator'})) return [for (final o in f.opts) if (o != 'Open') o];
  if (spec.type == tOpportunity && f.key == 'status' && !Perms.hasAny({'org_admin', 'coordinator'})) return [for (final o in f.opts) if (o != 'Rejected') o];
  if (spec.type == tApplication && f.key == 'status' && !Perms.hasAny({'org_admin', 'coordinator'})) return [for (final o in f.opts) if (o != 'Shortlisted') o];
  if (spec.type == tApplication && f.key == 'status' && !Perms.hasAny({'org_admin', 'coordinator'})) return [for (final o in f.opts) if (o != 'Selected') o];
  return f.opts;
}

/// Called when a field changes in a form (dependent choices).
void domainOnChange(Spec spec, String key, Map<String, dynamic> v) {
}


// ====================================================================== alumni rules
void _say(String m) {
  final c = navKey.currentContext;
  if (c != null) toast(c, m);
}

Future<Rec?> _me() async {
  final m = AppState.instance.mobile;
  return (await Store.list(tAlumnus)).where((a) => a.s('mobile') == m).firstOrNull;
}

/// Light red = follow-up date passed, orange = follow-up within 10 days or birthday within 7 days, green = active.
int alumnusAlert(Rec r) {
  if (r.s('status') == 'Inactive') return 0;
  final f = r.s('followUpDate');
  if (f.isNotEmpty) {
    final a = dateAlert(f, 10);
    if (a >= 2) return a;
  }
  return birthdaySoon(r, 7) ? 2 : 1;
}

bool birthdaySoon(Rec r, int days) {
  final b = parseDate(r.s('birthday'));
  if (b == null) return false;
  final t = today();
  var next = DateTime(t.year, b.month, b.day);
  if (next.isBefore(t)) next = DateTime(t.year + 1, b.month, b.day);
  return next.difference(t).inDays <= days;
}

/// Pledge not paid by its due date = light red, due within 10 days = orange, received = green.
int donationAlert(Rec r) {
  final s = r.s('status');
  if (s == 'Received') return 1;
  if (s == 'Cancelled') return 0;
  return r.s('pledgeDue').isEmpty ? 2 : dateAlert(r.s('pledgeDue'), 10);
}

Future<Map<String, dynamic>?> alumnusBefore(Map<String, dynamic> data, Rec? existing) async {
  data['mobile'] = normMobile('${data['mobile'] ?? ''}');
  return data;
}

/// Name, batch, employer and city appear in the shared directory only when the alumnus agreed (and disappear when they withdraw).
Future<void> alumnusAfter(Rec r) async {
  final all = await Store.list(tListing);
  final mine = all.where((l) => l.s('alumnusId') == r.id).toList();
  if (r.s('consent') == 'Yes' && r.s('status') != 'Inactive') {
    final data = {'name': r.s('name'), 'batch': r.s('batch'), 'course': r.s('course'), 'employer': r.s('employer'), 'city': r.s('city'), 'alumnusId': r.id, 'mobile': r.s('mobile')};
    await Store.save(tListing, id: mine.firstOrNull?.id, data: data, audit: false);
  } else {
    for (final l in mine) {
      await Store.remove(l, 'Removed from the directory: ${r.s('name')}');
    }
  }
}

Future<Map<String, dynamic>?> registrationBefore(Map<String, dynamic> data, Rec? existing) async {
  final app = AppState.instance;
  final me = await _me();
  var aid = '${data['alumnusId'] ?? ''}';
  if (aid.isEmpty && me != null) {
    aid = me.id;
    data['alumnusId'] = aid;
  }
  final a = aid.isEmpty ? null : await Store.get(aid);
  data['who'] = a?.s('name') ?? existing?.s('who') ?? app.userName;
  data['mobile'] = a?.s('mobile').isNotEmpty == true ? a!.s('mobile') : (existing?.s('mobile').isNotEmpty == true ? existing!.s('mobile') : app.mobile);
  if (existing == null) {
    final ev = await Store.get('${data['eventId'] ?? ''}');
    final regs = (await Store.list(tRegistration)).where((x) => x.s('eventId') == '${data['eventId']}' && x.s('status') != 'Cancelled');
    if (regs.any((x) => x.s('mobile') == data['mobile'])) {
      _say('This person is already registered for the event.');
      return null;
    }
    final cap = int.tryParse(ev?.s('capacity') ?? '') ?? 0;
    final seats = regs.fold<int>(0, (s, x) => s + 1 + (int.tryParse(x.s('guests')) ?? 0));
    if (cap > 0 && seats + 1 + (int.tryParse('${data['guests'] ?? ''}') ?? 0) > cap) {
      _say('The event is full.');
      return null;
    }
  }
  return data;
}

Future<Map<String, dynamic>?> donationBefore(Map<String, dynamic> data, Rec? existing) async {
  final app = AppState.instance;
  final aid = '${data['alumnusId'] ?? ''}';
  final a = aid.isEmpty ? await _me() : await Store.get(aid);
  if (a != null && aid.isEmpty) data['alumnusId'] = a.id;
  if ('${data['donorName'] ?? ''}'.isEmpty && a != null) data['donorName'] = a.s('name');
  data['mobile'] = a?.s('mobile').isNotEmpty == true ? a!.s('mobile') : (existing?.s('mobile').isNotEmpty == true ? existing!.s('mobile') : app.mobile);
  if ((double.tryParse('${data['amount'] ?? ''}') ?? 0) <= 0) {
    _say('Enter the amount.');
    return null;
  }
  if ('${data['kind']}' == 'Pledge' && '${data['status']}' == 'Received') data['kind'] = 'Donation';
  if ('${data['kind']}' == 'Donation' && '${data['status']}' == 'Pledged' && !Perms.hasAny({'org_admin', 'coordinator'})) data['kind'] = 'Pledge';
  return data;
}

Future<Map<String, dynamic>?> oppBefore(Map<String, dynamic> data, Rec? existing) async {
  final app = AppState.instance;
  data['postedBy'] = existing?.s('postedBy').isNotEmpty == true ? existing!.s('postedBy') : app.userName;
  data['mobile'] = existing?.s('mobile').isNotEmpty == true ? existing!.s('mobile') : app.mobile;
  return data;
}

Future<Map<String, dynamic>?> appBefore(Map<String, dynamic> data, Rec? existing) async {
  final app = AppState.instance;
  if ('${data['applicantName'] ?? ''}'.isEmpty) data['applicantName'] = existing?.s('applicantName').isNotEmpty == true ? existing!.s('applicantName') : app.userName;
  data['mobile'] = existing?.s('mobile').isNotEmpty == true ? existing!.s('mobile') : app.mobile;
  return data;
}

Future<Map<String, dynamic>?> surveyBefore(Map<String, dynamic> data, Rec? existing) async {
  final app = AppState.instance;
  final me = await _me();
  if ('${data['alumnusId'] ?? ''}'.isEmpty && me != null) data['alumnusId'] = me.id;
  data['who'] = existing?.s('who').isNotEmpty == true ? existing!.s('who') : (me?.s('name') ?? app.userName);
  data['mobile'] = existing?.s('mobile').isNotEmpty == true ? existing!.s('mobile') : app.mobile;
  if ('${data['date'] ?? ''}'.isEmpty) data['date'] = dateStr(today());
  return data;
}
