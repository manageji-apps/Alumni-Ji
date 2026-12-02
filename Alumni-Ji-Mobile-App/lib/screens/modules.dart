import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/perms.dart';
import '../core/store.dart';
import '../core/util.dart';
import '../ui.dart';
import 'forms.dart';
import 'notifications_screen.dart';
import 'reports_screen.dart';
import 'users_screen.dart';
import 'backup_screen.dart';


/// One module of the app (a tile on the phone dashboard, an entry in the Windows sidebar).
class Module {
  final IconData icon;
  final String label;
  final Color color;
  final bool Function() visible;
  final Widget Function() build;
  final bool badge; // pending-approval badge
  const Module(this.icon, this.label, this.color, this.visible, this.build, {this.badge = false});
}

List<Module> allModules() => [
      Module(Icons.school_rounded, 'Alumni', const Color(0xFF2F6AE0), () => Perms.canRead(tAlumnus), () => EntityListScreen(spec: specAlumnus)),
      Module(Icons.contacts_rounded, 'Alumni directory', const Color(0xFF2EA66B), () => Perms.canRead(tListing), () => EntityListScreen(spec: specListing)),
      Module(Icons.celebration_rounded, 'Events', const Color(0xFFF0668F), () => Perms.canRead(tEvent), () => EntityListScreen(spec: specEvent)),
      Module(Icons.how_to_reg_rounded, 'Event registrations', const Color(0xFF8B6CF0), () => Perms.canRead(tRegistration), () => EntityListScreen(spec: specRegistration)),
      Module(Icons.volunteer_activism_rounded, 'Donations & pledges', const Color(0xFFF08A24), () => Perms.canRead(tDonation), () => EntityListScreen(spec: specDonation, prefill: {'date': dateStr(today())})),
      Module(Icons.work_rounded, 'Mentoring & jobs', const Color(0xFF2F6AE0), () => Perms.canRead(tOpportunity), () => EntityListScreen(spec: specOpportunity)),
      Module(Icons.send_rounded, 'Applications', const Color(0xFF2EA66B), () => Perms.canRead(tApplication), () => EntityListScreen(spec: specApplication)),
      Module(Icons.campaign_rounded, 'Newsletters & announcements', const Color(0xFF8B6CF0), () => Perms.canRead(tAnnouncement), () => EntityListScreen(spec: specAnnouncement)),
      Module(Icons.poll_rounded, 'Career updates & feedback', const Color(0xFFF0668F), () => Perms.canRead(tSurvey), () => EntityListScreen(spec: specSurvey, prefill: {'date': dateStr(today())})),

      Module(Icons.apartment_rounded, 'Campuses', const Color(0xFF8B6CF0), () => Perms.canRead(tUnit), () => EntityListScreen(spec: specUnit)),
      Module(Icons.notifications_active_rounded, 'Alerts', accentViolet, () => true, () => const NotificationsScreen()),
      Module(Icons.insights_rounded, 'Reports', accentSky, () => Perms.reports, () => const ReportsScreen()),
      Module(Icons.manage_accounts_rounded, 'Users', accentViolet, () => AppState.instance.isAdmin, () => const UsersScreen()),
      Module(Icons.how_to_reg_rounded, 'Approvals', accentPink, () => AppState.instance.isAdmin, () => const UsersScreen(), badge: true),
      Module(Icons.backup_rounded, 'Backup', accentGreen, () => true, () => const BackupScreen()),
    ];

List<Module> visibleModules() => [for (final m in allModules()) if (m.visible()) m];

/// "+" shortcuts. Only what this person's roles may add.
List<(IconData, String, Color, Widget Function())> quickAddItems() => [
      if (Perms.canWrite(tAlumnus)) (Icons.school_rounded, 'Add an alumnus', const Color(0xFF2F6AE0), () => EntityEditScreen(spec: specAlumnus)),
      if (Perms.canWrite(tEvent)) (Icons.celebration_rounded, 'Create an event', const Color(0xFFF0668F), () => EntityEditScreen(spec: specEvent)),
      if (Perms.canWrite(tDonation)) (Icons.volunteer_activism_rounded, 'Record a donation / pledge', const Color(0xFFF08A24), () => EntityEditScreen(spec: specDonation, prefill: {'date': dateStr(today())})),
      if (Perms.canWrite(tAnnouncement)) (Icons.campaign_rounded, 'Send a newsletter / announcement', const Color(0xFF8B6CF0), () => EntityEditScreen(spec: specAnnouncement, prefill: {'date': dateStr(today())})),
      if (Perms.canWrite(tSurvey)) (Icons.poll_rounded, 'Share a career update', const Color(0xFFF0668F), () => EntityEditScreen(spec: specSurvey, prefill: {'date': dateStr(today())})),

    ];
