import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';

import '../../data/app_database.dart';
import '../../l10n/l10n.dart';
import '../../services/hub/hub_service.dart';
import '../../services/profiles/app_session.dart';
import '../../services/profiles/profile_service.dart';
import 'profile_switcher.dart';

/// Profile verwalten: Akten für weitere Personen (z. B. Kinder), auf Wunsch
/// mit weiteren Eltern über den Familienserver geteilt.
class ProfilesPage extends StatelessWidget {
  const ProfilesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = AppSessionScope.maybeOf(context);
    final l10n = context.l10n;
    if (session == null) return const SizedBox.shrink();
    final hub = HubService.instance;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.profilesTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('profiles-add'),
        onPressed: () => _edit(context, session, null),
        icon: const Icon(Icons.person_add_alt),
        label: Text(l10n.profilesAdd),
      ),
      body: StreamBuilder<List<Profile>>(
        stream: session.profiles.watch(myUserId: hub?.account?.userId),
        builder: (context, snapshot) {
          final list = snapshot.data ?? const <Profile>[];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Text(l10n.profilesIntro),
              const SizedBox(height: 12),
              for (final p in list)
                Card(
                  elevation: 0,
                  child: ListTile(
                    leading: ProfileAvatar(profile: p),
                    title: Text(p.name),
                    subtitle: Text(
                      [
                        profileKindLabel(l10n, p),
                        if (p.birthYear != null) '${p.birthYear}',
                        if (p.id == session.profile.id) l10n.profilesActive,
                        if (_sharedCount(p, hub) > 0)
                          l10n.profilesSharedWith(_sharedCount(p, hub)),
                      ].join(' · '),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _edit(context, session, p),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static int _sharedCount(Profile p, HubService? hub) {
    final me = hub?.account?.userId;
    return ProfileService.managersOf(p).where((u) => u != me).length;
  }

  Future<void> _edit(
    BuildContext context,
    AppSession session,
    Profile? profile,
  ) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AppSessionScope(
        session: session,
        child: ProfileEditPage(profile: profile),
      ),
    ),
  );
}

class ProfileEditPage extends StatefulWidget {
  const ProfileEditPage({super.key, this.profile});

  final Profile? profile;

  @override
  State<ProfileEditPage> createState() => _ProfileEditPageState();
}

class _ProfileEditPageState extends State<ProfileEditPage> {
  late final _name = TextEditingController(text: widget.profile?.name ?? '');
  late final _year = TextEditingController(
    text: widget.profile?.birthYear?.toString() ?? '',
  );
  late String _kind = widget.profile?.kind ?? 'child';
  late String? _color = widget.profile?.color;
  late final Set<String> _managers = {
    if (widget.profile != null) ...ProfileService.managersOf(widget.profile!),
  };
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _year.dispose();
    super.dispose();
  }

  Future<void> _save(AppSession session) async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() => _busy = true);
    final year = int.tryParse(_year.text.trim());
    final hub = HubService.instance;
    final me = hub?.account?.userId;
    final managers = {?me, ..._managers}.toList();
    final existing = widget.profile;
    if (existing == null) {
      await session.profiles.create(
        name: name,
        kind: _kind,
        birthYear: year,
        color: _color,
        managedBy: me == null ? const [] : managers,
      );
    } else {
      await session.profiles.update(
        existing.id,
        name: name,
        kind: existing.isSelf ? null : _kind,
        birthYear: Value(year),
        color: Value(_color),
        managedBy: existing.isSelf || me == null ? null : managers,
      );
      if (existing.id == session.profile.id) await session.reloadProfile();
    }
    if (hub != null && hub.connected) hub.syncNow().ignore();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _remove(AppSession session, Profile profile) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_outline),
        title: Text(l10n.profilesRemoveTitle(profile.name)),
        content: Text(l10n.profilesRemoveText),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.profilesRemoveAction),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    if (session.profile.id == profile.id) {
      final self = await session.profiles.ensureSelf();
      navigator.popUntil((r) => r.isFirst);
      await session.switchTo(self.id);
    }
    await HubService.instance?.idle();
    // Im Familienserver bekannte Profile bleiben dort (andere Mai-Apps).
    final known = HubService.instance?.connected == true &&
        profile.hubSpaceId != null;
    await session.profiles.remove(profile, keepProfile: known);
    if (navigator.mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final session = AppSessionScope.maybeOf(context)!;
    final l10n = context.l10n;
    final profile = widget.profile;
    final hub = HubService.instance;
    final members = hub?.otherMembers ?? const [];
    final isSelf = profile?.isSelf ?? false;
    return Scaffold(
      appBar: AppBar(
        title: Text(profile == null ? l10n.profilesAdd : l10n.profilesEdit),
        actions: [
          if (profile != null && !isSelf)
            IconButton(
              tooltip: l10n.profilesRemoveAction,
              onPressed: _busy ? null : () => _remove(session, profile),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            key: const ValueKey('profile-name'),
            controller: _name,
            autofocus: profile == null,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: l10n.profilesName),
          ),
          const SizedBox(height: 12),
          if (!isSelf) ...[
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'adult', label: Text(l10n.profilesKindAdult)),
                ButtonSegment(value: 'child', label: Text(l10n.profilesKindChild)),
                ButtonSegment(value: 'pet', label: Text(l10n.profilesKindPet)),
              ],
              selected: {_kind},
              onSelectionChanged: (v) => setState(() => _kind = v.first),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _year,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: l10n.profilesBirthYear),
          ),
          const SizedBox(height: 16),
          Text(l10n.profilesColor),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final c in profilePalette)
                ChoiceChip(
                  label: const SizedBox(width: 8),
                  avatar: CircleAvatar(backgroundColor: c, radius: 10),
                  selected: _color == _hex(c),
                  onSelected: (_) => setState(() => _color = _hex(c)),
                ),
            ],
          ),
          if (!isSelf && hub != null && hub.connected) ...[
            const SizedBox(height: 24),
            Text(
              l10n.profilesShareTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              members.isEmpty
                  ? l10n.profilesShareNoFamily
                  : l10n.profilesShareText,
            ),
            for (final m in members)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _managers.contains(m['user_id']),
                title: Text('${m['handle']}'),
                onChanged: (v) => setState(() {
                  final id = m['user_id'] as String;
                  v == true ? _managers.add(id) : _managers.remove(id);
                }),
              ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            key: const ValueKey('profile-save'),
            onPressed: _busy ? null : () => _save(session),
            child: Text(l10n.commonSave),
          ),
        ],
      ),
    );
  }

  static String _hex(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
