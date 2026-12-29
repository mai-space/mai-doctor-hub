import 'package:flutter/material.dart';

import '../../data/app_database.dart';
import '../../l10n/l10n.dart';
import '../../services/hub/hub_service.dart';
import '../../services/profiles/app_session.dart';
import 'profiles_page.dart';

/// Farbe eines Profils (`#RRGGBB`) oder eine aus der ID abgeleitete.
Color profileColor(Profile p, ColorScheme scheme) {
  final raw = p.color;
  if (raw != null && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(raw)) {
    return Color(int.parse('FF${raw.substring(1)}', radix: 16));
  }
  return profilePalette[p.id.hashCode.abs() % profilePalette.length];
}

/// Ruhige, gut lesbare Farben für Profil-Chips.
const profilePalette = [
  Color(0xFF2E7D6B),
  Color(0xFF3F6CB4),
  Color(0xFF8E5BB5),
  Color(0xFFC0623A),
  Color(0xFF9A7B12),
  Color(0xFFB3456E),
];

String profileInitial(Profile p) {
  final s = p.short?.trim();
  if (s != null && s.isNotEmpty) return s;
  final name = p.name.trim();
  return name.isEmpty ? '?' : String.fromCharCodes(name.runes.take(1)).toUpperCase();
}

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.profile, this.radius = 18});

  final Profile profile;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final color = profileColor(profile, Theme.of(context).colorScheme);
    return CircleAvatar(
      radius: radius,
      backgroundColor: color,
      foregroundColor: Colors.white,
      child: Text(
        profileInitial(profile),
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: radius * 0.85,
        ),
      ),
    );
  }
}

/// Kopf-Knopf „Für wen?“: zeigt das aktive Profil, Tipp öffnet die Auswahl.
/// Ohne [AppSessionScope] (Tests) unsichtbar.
class ProfileButton extends StatelessWidget {
  const ProfileButton({super.key});

  @override
  Widget build(BuildContext context) {
    final session = AppSessionScope.maybeOf(context);
    if (session == null) return const SizedBox.shrink();
    final profile = session.profile;
    return Tooltip(
      message: context.l10n.profilesSwitchTooltip,
      child: InkWell(
        key: const ValueKey('profile-button'),
        customBorder: const StadiumBorder(),
        onTap: () => showProfileSwitcher(context),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ProfileAvatar(profile: profile),
              const SizedBox(width: 4),
              const Icon(Icons.expand_more, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

/// Profilauswahl (Avatar-Chips), Standard ist das eigene Profil.
Future<void> showProfileSwitcher(BuildContext context) async {
  final session = AppSessionScope.maybeOf(context);
  if (session == null) return;
  final myUserId = HubService.instance?.account?.userId;
  final list = await session.profiles.list(myUserId: myUserId);
  if (!context.mounted) return;
  final chosen = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final l10n = context.l10n;
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              l10n.profilesSwitchTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(l10n.profilesSwitchSubtitle),
            const SizedBox(height: 12),
            for (final p in list)
              ListTile(
                key: ValueKey('profile-${p.id}'),
                leading: ProfileAvatar(profile: p),
                title: Text(p.name),
                subtitle: Text(profileKindLabel(l10n, p)),
                trailing: p.id == session.profile.id
                    ? const Icon(Icons.check_circle)
                    : null,
                onTap: () => Navigator.pop(context, p.id),
              ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.manage_accounts_outlined),
              title: Text(l10n.profilesManage),
              onTap: () => Navigator.pop(context, '#manage'),
            ),
          ],
        ),
      );
    },
  );
  if (chosen == null || !context.mounted) return;
  if (chosen == '#manage') {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ProfilesPage()),
    );
    return;
  }
  await session.switchTo(chosen);
}

String profileKindLabel(AppLocalizations l10n, Profile p) {
  if (p.isSelf) return l10n.profilesKindSelf;
  return switch (p.kind) {
    'child' => l10n.profilesKindChild,
    'pet' => l10n.profilesKindPet,
    _ => l10n.profilesKindAdult,
  };
}
