import 'package:flutter/material.dart';

import '../services/user_preferences_services.dart';

class SettingsDialog extends StatefulWidget {
  const SettingsDialog({
    super.key,
    required this.settings,
    required this.preferences,
    required this.onChanged,
    required this.onCloseApplication,
    this.initialError,
    this.dataError,
    this.onTestSound,
  });
  final UserSettings settings;
  final UserPreferencesServices preferences;
  final ValueChanged<UserSettings> onChanged;
  final Future<bool> Function() onCloseApplication;
  final String? initialError;
  final String? Function()? dataError;
  final Future<void> Function()? onTestSound;
  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late UserSettings settings;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    settings = widget.settings;
    error = widget.initialError;
    widget.preferences.changes.addListener(refreshSettings);
    refreshSettings();
  }

  Future<void> refreshSettings() async {
    try {
      final current = await widget.preferences.loadSettings();
      if (mounted) setState(() => settings = current);
    } catch (_) {
      // Keep the existing values and the operation's actionable error message.
    }
  }

  @override
  void dispose() {
    widget.preferences.changes.removeListener(refreshSettings);
    super.dispose();
  }

  Future<void> change({bool? sound, bool? tracking}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (sound != null) await widget.preferences.saveSound(sound);
      if (tracking != null) await widget.preferences.saveTracking(tracking);
      // Another dialog may have saved a different preference while this one
      // was open. Publish the serialized store snapshot, not this dialog's copy.
      final updated = await widget.preferences.loadSettings();
      // The parent can still be mounted after this dialog was dismissed.
      widget.onChanged(updated);
      if (!mounted) return;
      setState(() => settings = updated);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Preferința nu a putut fi salvată. Încearcă din nou.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> closeApplication() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final closed = await widget.onCloseApplication();
      if (!closed && mounted) {
        setState(
          () => error = widget.dataError?.call() ?? 'Aplicația rămâne deschisă deoarece datele nu au putut fi salvate.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Aplicația nu a putut fi închisă. Încearcă din nou.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Setări'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        SwitchListTile(
          title: const Text('Sunete de notificare'),
          subtitle: const Text('Alarme și finalul sesiunilor de focus'),
          value: settings.sound,
          onChanged: busy ? null : (v) => change(sound: v),
        ),
        if (widget.onTestSound != null)
          TextButton.icon(
            onPressed: busy ? null : widget.onTestSound,
            icon: const Icon(Icons.volume_up_outlined),
            label: const Text('Testează sunetul'),
          ),
        SwitchListTile(
          title: const Text('Urmărește cursorul'),
          value: settings.tracking,
          onChanged: busy ? null : (v) => change(tracking: v),
        ),
        const Text(
          'Windows poate redeschide Grigoraș la alarmă, chiar dacă închizi aplicația. Calculatorul trebuie să fie pornit și contul conectat.',
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Înapoi'),
      ),
      TextButton(
        onPressed: busy ? null : closeApplication,
        child: Text(busy ? 'Se salvează…' : 'Închide aplicația'),
      ),
    ],
  );
}
