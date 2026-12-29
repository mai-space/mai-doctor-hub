import 'package:flutter/material.dart';

import '../../data/database_provider.dart';
import '../../data/repositories/settings_repository.dart';
import '../../l10n/l10n.dart';
import '../../services/app_lock.dart';
import '../../services/profiles/app_session.dart';

/// Einstellungen → App-Sperre.
class SecuritySection extends StatelessWidget {
  const SecuritySection({super.key});

  Future<void> _toggle(BuildContext context, bool value) async {
    final lock = AppLockScope.of(context);
    final settings = SettingsRepository(DatabaseScope.of(context));
    final session = AppSessionScope.maybeOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    if (value) {
      if (!await lock.authenticator.isAvailable()) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.settingsLockNoDeviceLock)),
        );
        return;
      }
      if (!await lock.enableWithConfirmation()) return;
    } else {
      if (!await lock.disableWithConfirmation()) return;
    }
    await settings.setAppLock(value);
    // v20: Die Sperre gilt für die ganze App – auch in der Hauptdatenbank
    // merken, aus der sie beim Start gelesen wird.
    final main = session?.profiles.main;
    if (main != null && !identical(main, settings.database)) {
      await SettingsRepository(main).setAppLock(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lock = AppLockScope.of(context);
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.settingsSecuritySection,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.fingerprint),
          title: Text(l10n.settingsLockTitle),
          subtitle: Text(l10n.settingsLockSubtitle),
          value: lock.enabled,
          onChanged: lock.authenticating ? null : (v) => _toggle(context, v),
        ),
      ],
    );
  }
}
