import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mai_hub_client/mai_hub_client.dart' show HubLink, InviteLink;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../l10n/l10n.dart';
import '../../services/assistant/assistant_model.dart';
import '../../services/hub/hub_service.dart';

/// Einstellungen → Familienserver (optional): verbinden, Familie, Kopplung,
/// Wiederherstellung, KI über den eigenen Server.
class HubPage extends StatelessWidget {
  const HubPage({super.key, required this.hub});

  final HubService hub;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.hubTitle)),
      body: ListenableBuilder(
        listenable: hub,
        builder: (context, _) => hub.connected
            ? _Connected(hub: hub)
            : _NotConnected(hub: hub),
      ),
    );
  }
}

/// Kurzer Stand für die Einstellungsseite.
class HubSettingsTile extends StatelessWidget {
  const HubSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final hub = HubService.instance;
    if (hub == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) => ListTile(
        key: const ValueKey('settings-hub'),
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          hub.connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
        ),
        title: Text(l10n.hubTitle),
        subtitle: Text(
          hub.connected
              ? (hub.error ?? l10n.hubTileConnected(hub.account!.handle))
              : l10n.hubTileOff,
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => HubPage(hub: hub)),
        ),
      ),
    );
  }
}

class _NotConnected extends StatelessWidget {
  const _NotConnected({required this.hub});

  final HubService hub;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Icon(Icons.family_restroom, size: 48, color: theme.colorScheme.primary),
        const SizedBox(height: 12),
        Text(l10n.hubIntroTitle, style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(l10n.hubIntroText),
        const SizedBox(height: 12),
        _Bullet(icon: Icons.lock_outline, text: l10n.hubIntroE2e),
        _Bullet(icon: Icons.dns_outlined, text: l10n.hubIntroOwnServer),
        _Bullet(icon: Icons.phone_android, text: l10n.hubIntroLocalFirst),
        const SizedBox(height: 24),
        FilledButton.icon(
          key: const ValueKey('hub-connect'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => HubConnectPage(hub: hub)),
          ),
          icon: const Icon(Icons.link),
          label: Text(l10n.hubConnect),
        ),
      ],
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

enum _Mode { register, pair, recover }

/// Verbinden: Adresse prüfen, dann neues Konto, Kopplung oder
/// Wiederherstellung.
class HubConnectPage extends StatefulWidget {
  const HubConnectPage({super.key, required this.hub});

  final HubService hub;

  @override
  State<HubConnectPage> createState() => _HubConnectPageState();
}

class _HubConnectPageState extends State<HubConnectPage> {
  final _server = TextEditingController();
  final _handle = TextEditingController();
  final _code = TextEditingController();
  final _invite = TextEditingController();
  final _link = TextEditingController();
  final _recovery = TextEditingController();
  _Mode _mode = _Mode.register;
  Map<String, dynamic>? _info;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_server, _handle, _code, _invite, _link, _recovery]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on HubSetupException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = '$e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _check() => _run(() async {
    // Einladungslink eingefügt? Adresse steht darin.
    final link = HubLink.tryParse(_server.text);
    if (link is InviteLink) {
      _invite.text = _server.text.trim();
      _server.text = link.server;
      _mode = _Mode.register;
    }
    _info = await HubService.checkServer(_server.text);
  });

  Future<void> _submit() => _run(() async {
    final server = _info!['url'] as String;
    switch (_mode) {
      case _Mode.register:
        if (_handle.text.trim().isEmpty) {
          throw HubSetupException(context.l10n.hubErrorHandle);
        }
        await widget.hub.register(
          server: server,
          handle: _handle.text,
          setupCode: _code.text,
          invite: _invite.text.trim().isEmpty ? null : _invite.text,
        );
      case _Mode.pair:
        await widget.hub.pair(_link.text);
      case _Mode.recover:
        await widget.hub.recover(
          server: server,
          handle: _handle.text,
          recoveryKey: _recovery.text,
        );
    }
    if (mounted) Navigator.pop(context);
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final info = _info;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.hubConnect)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(l10n.hubServerHint),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('hub-server'),
            controller: _server,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: l10n.hubServerLabel,
              hintText: 'https://hub.example.org',
            ),
            onChanged: (_) => setState(() => _info = null),
          ),
          const SizedBox(height: 12),
          if (info == null)
            FilledButton(
              key: const ValueKey('hub-check'),
              onPressed: _busy ? null : _check,
              child: Text(l10n.hubCheck),
            ),
          if (info != null) ...[
            Card(
              elevation: 0,
              child: ListTile(
                leading: const Icon(Icons.verified_outlined),
                title: Text(l10n.hubServerOk),
                subtitle: Text('${info['url']} · v${info['version'] ?? '?'}'),
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<_Mode>(
              segments: [
                ButtonSegment(
                  value: _Mode.register,
                  label: Text(l10n.hubModeRegister),
                ),
                ButtonSegment(value: _Mode.pair, label: Text(l10n.hubModePair)),
                ButtonSegment(
                  value: _Mode.recover,
                  label: Text(l10n.hubModeRecover),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (v) => setState(() => _mode = v.first),
            ),
            const SizedBox(height: 12),
            ..._fields(l10n, info),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('hub-submit'),
              onPressed: _busy ? null : _submit,
              child: Text(l10n.hubConnect),
            ),
          ],
          if (_busy) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _fields(AppLocalizations l10n, Map<String, dynamic> info) {
    switch (_mode) {
      case _Mode.register:
        return [
          Text(l10n.hubRegisterText),
          const SizedBox(height: 8),
          TextField(
            controller: _handle,
            autocorrect: false,
            decoration: InputDecoration(labelText: l10n.hubHandle),
          ),
          if (info['needs_setup'] == true) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _code,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.hubSetupCode,
                helperText: l10n.hubSetupCodeHelp,
              ),
            ),
          ] else ...[
            const SizedBox(height: 8),
            TextField(
              controller: _invite,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: l10n.hubInvite,
                helperText: l10n.hubInviteHelp,
              ),
            ),
          ],
        ];
      case _Mode.pair:
        return [
          Text(l10n.hubPairText),
          const SizedBox(height: 8),
          TextField(
            controller: _link,
            autocorrect: false,
            maxLines: 3,
            minLines: 1,
            decoration: InputDecoration(labelText: l10n.hubPairLink),
          ),
        ];
      case _Mode.recover:
        return [
          Text(l10n.hubRecoverText),
          const SizedBox(height: 8),
          TextField(
            controller: _handle,
            autocorrect: false,
            decoration: InputDecoration(labelText: l10n.hubHandle),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _recovery,
            autocorrect: false,
            decoration: InputDecoration(labelText: l10n.hubRecoveryKey),
          ),
        ];
    }
  }
}

class _Connected extends StatelessWidget {
  const _Connected({required this.hub});

  final HubService hub;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final acc = hub.account!;
    final last = hub.lastSync;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Card(
          elevation: 0,
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
          child: ListTile(
            leading: const Icon(Icons.cloud_done_outlined),
            title: Text(l10n.hubConnectedAs(acc.handle)),
            subtitle: Text(
              [
                acc.server,
                if (hub.syncing)
                  l10n.hubSyncing
                else if (last != null)
                  l10n.hubLastSync(
                    DateFormat(l10n.settingsDateTimePattern).format(last),
                  ),
              ].join('\n'),
            ),
          ),
        ),
        if (hub.waitingForKeys)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(l10n.hubWaitingForKeys),
          ),
        if (hub.error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              hub.error!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          key: const ValueKey('hub-sync'),
          onPressed: hub.syncing ? null : () => hub.syncNow(),
          icon: const Icon(Icons.sync),
          label: Text(l10n.hubSyncNow),
        ),
        const SizedBox(height: 24),
        Text(l10n.hubFamilyTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        if (hub.familyId == null) ...[
          Text(l10n.hubFamilyNone),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _createFamily(context),
            icon: const Icon(Icons.group_add_outlined),
            label: Text(l10n.hubFamilyCreate),
          ),
        ] else ...[
          if (hub.familyName != null) Text(hub.familyName!),
          for (final m in hub.families.first['members'] as List? ?? const [])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_outline),
              title: Text('${(m as Map)['handle']}'),
              subtitle: Text(
                m['role'] == 'admin' ? l10n.hubRoleAdmin : l10n.hubRoleMember,
              ),
            ),
          if (hub.isFamilyAdmin)
            OutlinedButton.icon(
              onPressed: () => _showLink(
                context,
                title: l10n.hubInviteTitle,
                text: l10n.hubInviteShowText,
                load: hub.inviteText,
              ),
              icon: const Icon(Icons.qr_code_2),
              label: Text(l10n.hubInviteCreate),
            ),
        ],
        const SizedBox(height: 24),
        Text(l10n.hubAiTitle, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(l10n.hubAiText),
        RadioGroup<AiSource>(
          groupValue: hub.aiSource,
          onChanged: (v) => _setAi(context, v!),
          child: Column(
            children: [
              RadioListTile<AiSource>(
                contentPadding: EdgeInsets.zero,
                value: AiSource.device,
                title: Text(l10n.hubAiDevice),
                subtitle: Text(l10n.hubAiDeviceText),
              ),
              RadioListTile<AiSource>(
                key: const ValueKey('hub-ai-server'),
                contentPadding: EdgeInsets.zero,
                value: AiSource.hub,
                enabled: hub.aiEnabledOnServer,
                title: Text(l10n.hubAiServer),
                subtitle: Text(
                  !hub.aiEnabledOnServer
                      ? l10n.hubAiServerOff
                      : hub.aiAvailable
                      ? l10n.hubAiServerText
                      : l10n.hubAiNotAllowed,
                ),
              ),
            ],
          ),
        ),
        if (hub.isFamilyAdmin && hub.aiEnabledOnServer)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: hub.aiAllowedForApp,
            title: Text(l10n.hubAiAllowFamily),
            onChanged: (v) => hub.setAiAllowed(v),
          ),
        const SizedBox(height: 24),
        Text(l10n.hubDevicesTitle, style: theme.textTheme.titleMedium),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.devices_other),
          title: Text(l10n.hubPairOther),
          subtitle: Text(l10n.hubPairOtherText),
          onTap: () => _showLink(
            context,
            title: l10n.hubPairOther,
            text: l10n.hubPairShowText,
            load: hub.deviceLinkText,
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.key_outlined),
          title: Text(l10n.hubRecoveryCreate),
          subtitle: Text(l10n.hubRecoveryCreateText),
          onTap: () => _showRecovery(context),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.fingerprint),
          title: Text(l10n.hubFingerprint),
          subtitle: FutureBuilder<String>(
            future: hub.fingerprint(),
            builder: (context, s) => SelectableText(s.data ?? '…'),
          ),
        ),
        const SizedBox(height: 16),
        TextButton.icon(
          onPressed: () => _disconnect(context),
          icon: const Icon(Icons.link_off),
          label: Text(l10n.hubDisconnect),
        ),
      ],
    );
  }

  Future<void> _setAi(BuildContext context, AiSource source) async {
    final l10n = context.l10n;
    if (source == AiSource.hub) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.dns_outlined),
          title: Text(l10n.hubAiConsentTitle),
          content: Text(l10n.hubAiConsentText),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.hubAiConsentAccept),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await hub.setAiSource(source);
    await AssistantModel.instance.refresh();
  }

  Future<void> _createFamily(BuildContext context) async {
    final l10n = context.l10n;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.hubFamilyCreate),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: l10n.hubFamilyName),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(l10n.commonSave),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null) return;
    await hub.createFamily(name);
  }

  Future<void> _showLink(
    BuildContext context, {
    required String title,
    required String text,
    required Future<String> Function() load,
  }) async {
    final l10n = context.l10n;
    final String link;
    try {
      link = await load();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.hubErrorServer('$e'))),
        );
      }
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(text),
              const SizedBox(height: 12),
              SizedBox(
                width: 220,
                height: 220,
                child: QrImageView(
                  data: link,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              SelectableText(link, style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: link)),
            child: Text(l10n.hubCopy),
          ),
          TextButton(
            onPressed: () =>
                SharePlus.instance.share(ShareParams(text: link)),
            child: Text(l10n.hubShare),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.commonClose),
          ),
        ],
      ),
    );
  }

  Future<void> _showRecovery(BuildContext context) async {
    final l10n = context.l10n;
    final String key;
    try {
      key = await hub.createRecoveryKey();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.hubErrorServer('$e'))),
        );
      }
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.key_outlined),
        title: Text(l10n.hubRecoveryCreate),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l10n.hubRecoveryShowText),
            const SizedBox(height: 12),
            SelectableText(
              key,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: key)),
            child: Text(l10n.hubCopy),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.hubRecoveryWritten),
          ),
        ],
      ),
    );
  }

  Future<void> _disconnect(BuildContext context) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.hubDisconnectTitle),
        content: Text(l10n.hubDisconnectText),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.hubDisconnect),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await hub.disconnect();
    await AssistantModel.instance.refresh();
  }
}
