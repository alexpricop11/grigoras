import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../controllers/app_controller.dart';
import '../models/app_data.dart';
import '../repositories/local_repository.dart';
import '../services/windows_access.dart';
import '../services/user_preferences_services.dart';
import 'settings_dialog.dart';
import '../services/desktop_window_service.dart';
import '../services/mascot_state_service.dart';
import 'grigoras_mascot.dart';

String when(DateTime? d) {
  if (d == null) return 'Fără dată';
  final v = d.toLocal();
  return '${v.day.toString().padLeft(2, '0')}.${v.month.toString().padLeft(2, '0')}.${v.year} ${v.hour.toString().padLeft(2, '0')}:${v.minute.toString().padLeft(2, '0')}';
}

class Companion extends StatefulWidget {
  const Companion({
    super.key,
    required this.username,
    this.controller,
    this.native = true,
    this.preferences,
    this.playAlarmSound,
    this.onExit,
  });
  final String username;
  final AppController? controller;
  final bool native;
  final UserPreferencesServices? preferences;
  final Future<void> Function()? playAlarmSound;
  final Future<void> Function()? onExit;
  @override
  State<Companion> createState() => _CompanionState();
}

class _CompanionState extends State<Companion> with WindowListener {
  late AppController c;
  bool panel = false, sound = true, tracking = true, transition = false;
  int tab = 0;
  bool? done = false;
  String query = '';
  String noteQuery = '';
  String focusQuery = '';
  final desktop = DesktopWindowService();
  final mascotKey = GlobalKey();
  Offset? _localMousePosition;
  String? feedingMessage;
  Timer? feedingTimer;
  bool isFeeding = false;
  bool notice = false;
  String? sounded;
  String? preferencesError;
  bool preferencesLoaded = false, closing = false;
  late final UserPreferencesServices preferences;
  @override
  void initState() {
    super.initState();
    c =
        widget.controller ??
        AppController(
          LocalRepository(
            Directory(
              '${Platform.environment['APPDATA'] ?? Directory.current.path}/Grigoras',
            ),
          ),
          windows: NativeWindowsAccess(),
        );
    preferences = widget.preferences ?? UserPreferencesServices();
    c.addListener(update);
    if (widget.native) windowManager.addListener(this);
    initialize();
  }

  Future<void> initialize() async {
    try {
      final settings = await preferences.loadSettings();
      sound = settings.sound;
      tracking = settings.tracking;
    } catch (_) {
      sound = false;
      preferencesError = 'Preferințele nu pot fi citite. Verifică setările înainte de a activa sunetul.';
    }
    if (!mounted) return;
    preferencesLoaded = true;
    if (widget.native) {
      await desktop.initialize();
      await windowManager.setPreventClose(true);
    }
    if (!mounted) return;
    if (!c.loaded) await c.load();
    if (mounted) update();
  }

  Future<void> playSound() async {
    try {
      await (widget.playAlarmSound?.call() ??
          SystemSound.play(SystemSoundType.alert));
    } catch (_) {
      if (mounted) {
        setState(
          () => preferencesError = 'Sunetul alarmei nu a putut fi redat. Notificarea rămâne disponibilă.',
        );
      }
    }
  }

  Future<bool> closeApplication() async {
    if (closing) return false;
    closing = true;
    try {
      final dataSaved = c.prepareToClose();
      await preferences.prepareToClose();
      if (!await dataSaved) {
        preferences.cancelClose();
        return false;
      }
      if (widget.onExit != null) {
        await widget.onExit!();
      } else if (widget.native) {
        await windowManager.destroy();
      }
      return true;
    } catch (_) {
      c.cancelClose();
      preferences.cancelClose();
      rethrow;
    } finally {
      closing = false;
    }
  }

  @override
  void onWindowClose() async {
    final closed = await closeApplication();
    if (!closed && mounted) await togglePanel(true);
  }

  void update() {
    if (!mounted || !preferencesLoaded) return;
    final first = c.data.queue.firstOrNull;
    if (first != null && sounded != first) {
      sounded = first;
      if (sound && (widget.native || widget.playAlarmSound != null)) {
        playSound();
      }
    }
    if (first == null) sounded = null;
    final nextNotice = c.data.queue.isNotEmpty || c.summary != null;
    if (widget.native && !panel && !transition && nextNotice != notice) {
      desktop.show(panel: false, notification: nextNotice);
    }
    notice = nextNotice;
    setState(() {});
  }

  @override
  void dispose() {
    feedingTimer?.cancel();
    if (widget.native) {
      windowManager.removeListener(this);
      windowManager.setPreventClose(false);
    }
    c.removeListener(update);
    if (widget.controller == null) c.dispose();
    super.dispose();
  }

  void feedMascot() {
    feedingTimer?.cancel();
    c.celebration = c.clock().add(const Duration(seconds: 3));
    setState(() {
      feedingMessage = 'Yummy! 🌻 Mulțumesc!';
      isFeeding = true;
    });
    feedingTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          feedingMessage = null;
          isFeeding = false;
        });
      }
    });
  }

  Future<void> togglePanel([bool? value]) async {
    if (transition) return;
    transition = true;
    final open = value ?? !panel;
    try {
      if (widget.native) {
        await desktop.show(
          panel: open,
          notification: c.data.queue.isNotEmpty || c.summary != null,
        );
      }
      if (mounted) setState(() => panel = open);
    } finally {
      transition = false;
    }
  }

  Widget _buildTaskbarTab(
    int index,
    IconData icon,
    String label, {
    VoidCallback? customTap,
  }) {
    final selected = customTap == null && tab == index;
    return InkWell(
      onTap:
          customTap ??
          () => setState(() {
            tab = index;
            query = '';
            noteQuery = '';
            focusQuery = '';
          }),
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFF59E0B).withValues(alpha: 0.25)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.3),
                    blurRadius: 6,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected
                  ? const Color(0xFFFBBF24)
                  : const Color(0xFF9CA3AF),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? Colors.white : const Color(0xFF9CA3AF),
                  fontWeight: selected ? FontWeight.w500 : FontWeight.normal,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  MascotMood get mood {
    var cursor = MascotMood.neutral;
    final p = c.pointer;
    if (tracking) {
      Offset? delta;
      if (_localMousePosition != null) {
        final box = mascotKey.currentContext?.findRenderObject() as RenderBox?;
        final center = box == null
            ? const Offset(90, 110)
            : box.localToGlobal(box.size.center(Offset.zero));
        delta = _localMousePosition! - center;
      } else if (p != null && desktop.anchor != null) {
        final box = mascotKey.currentContext?.findRenderObject() as RenderBox?;
        final center = box == null
            ? const Offset(140, 160)
            : box.localToGlobal(box.size.center(Offset.zero));
        delta = p.localX != null
            ? Offset(p.localX!, p.localY!) - center
            : Offset(p.x, p.y) - (desktop.anchor! + const Offset(140, 160));
      }

      if (delta != null && delta.distance > 15) {
        cursor = delta.dx.abs() > delta.dy.abs()
            ? (delta.dx > 0 ? MascotMood.right : MascotMood.left)
            : (delta.dy > 0 ? MascotMood.down : MascotMood.up);
      }
    }
    final periodicMood = c.isHappy ? MascotMood.happy : MascotMood.sad;
    return MascotStateService().resolve(
      alarm: c.data.queue.isNotEmpty,
      celebration: c.celebration?.isAfter(c.clock()) ?? false,
      focus: c.data.focus != null && !c.data.focus!.paused,
      greeting: c.loaded && c.greetingUntil.isAfter(c.clock()),
      idle: c.idle,
      allDone: c.daily.isNotEmpty && c.dailyDone == c.daily.length,
      cursor: cursor,
      periodicMood: periodicMood,
    );
  }

  Future<T?> safeDialog<T>({
    required BuildContext context,
    required WidgetBuilder builder,
  }) async {
    final route = DialogRoute<T>(
      context: context,
      builder: (dialogContext) => ListenableBuilder(
        listenable: c,
        builder: (_, child) => PopScope(
          canPop: !c.closing,
          child: ExcludeFocus(
            excluding: c.closing,
            child: AbsorbPointer(absorbing: c.closing, child: child),
          ),
        ),
        child: Builder(builder: builder),
      ),
    );
    final result = await Navigator.of(context).push(route);
    await route.completed;
    return result;
  }

  Future<void> _showTaskDialog({
    Task? original,
    String? prefillTitle,
    String? prefillDescription,
  }) async {
    final isNew = original == null;
    final t = original ?? Task(id: c.id(), title: '');
    final title = TextEditingController(text: prefillTitle ?? t.title),
        description = TextEditingController(
          text: prefillDescription ?? t.description,
        );
    final form = GlobalKey<FormState>();
    DateTime? due = t.due, alarm = t.alarm;
    var priority = t.priority, repeat = t.repeat;
    var submitted = false;
    Future<DateTime?> pick(DateTime? current) async {
      final now = c.clock().toLocal();
      final d = await showDatePicker(
        context: context,
        initialDate: (current ?? now).toLocal(),
        firstDate: DateTime(2000),
        lastDate: DateTime(2200),
      );
      if (d == null || !mounted) return current;
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime((current ?? now).toLocal()),
      );
      return time == null
          ? current
          : DateTime(d.year, d.month, d.day, time.hour, time.minute).toUtc();
    }

    if (!mounted) return;
    await safeDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, local) => AlertDialog(
          title: Text(isNew ? 'Task nou' : 'Editează taskul'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: title,
                      autofocus: true,
                      decoration: const InputDecoration(labelText: 'Titlu'),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Introdu un titlu'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: description,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Descriere'),
                    ),
                    DropdownButtonFormField<int>(
                      initialValue: priority,
                      decoration: const InputDecoration(
                        labelText: 'Prioritate',
                      ),
                      items: const [
                        DropdownMenuItem(value: 0, child: Text('Scăzută')),
                        DropdownMenuItem(value: 1, child: Text('Normală')),
                        DropdownMenuItem(value: 2, child: Text('Ridicată')),
                      ],
                      onChanged: (v) => priority = v!,
                    ),
                    DropdownButtonFormField<Repeat>(
                      initialValue: repeat,
                      decoration: const InputDecoration(labelText: 'Repetare'),
                      items: const [
                        DropdownMenuItem(
                          value: Repeat.none,
                          child: Text('Fără repetare'),
                        ),
                        DropdownMenuItem(
                          value: Repeat.daily,
                          child: Text('Zilnic'),
                        ),
                        DropdownMenuItem(
                          value: Repeat.weekly,
                          child: Text('Săptămânal'),
                        ),
                      ],
                      onChanged: (v) => repeat = v!,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () async {
                            final v = await pick(due);
                            local(() => due = v);
                          },
                          child: Text('Termen: ${when(due)}'),
                        ),
                        if (due != null)
                          IconButton(
                            tooltip: 'Elimină termenul',
                            onPressed: () => local(() => due = null),
                            icon: const Icon(Icons.clear),
                          ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () async {
                            final v = await pick(alarm);
                            local(() => alarm = v);
                          },
                          child: Text('Alarmă: ${when(alarm)}'),
                        ),
                        if (alarm != null)
                          IconButton(
                            tooltip: 'Elimină alarma',
                            onPressed: () => local(() => alarm = null),
                            icon: const Icon(Icons.clear),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Anulează'),
            ),
            FilledButton(
              onPressed: () async {
                if (submitted || c.closing || c.blocked) return;
                if (!form.currentState!.validate()) return;
                submitted = true;
                // Accept the edit before dismissing the route. Closing can
                // start during the route's reverse animation.
                final saved = c.putTask(
                  Task(
                    id: t.id,
                    title: title.text,
                    description: description.text,
                    priority: priority,
                    due: due,
                    alarm: alarm,
                    repeat: repeat,
                    completed: t.completed,
                    nextId: t.nextId,
                    alarmHandled: alarm == t.alarm ? t.alarmHandled : false,
                  ),
                );
                Navigator.pop(ctx, true);
                await saved;
              },
              child: const Text('Salvează'),
            ),
          ],
        ),
      ),
    );
    title.dispose();
    description.dispose();
  }

  Future<void> editTask([Task? original]) =>
      _showTaskDialog(original: original);

  Future<void> noteToTask(Note n) =>
      _showTaskDialog(prefillTitle: n.title, prefillDescription: n.content);

  Future<void> editNote([Note? n]) async {
    final title = TextEditingController(text: n?.title),
        body = TextEditingController(text: n?.content);
    final form = GlobalKey<FormState>();
    var submitted = false;
    await safeDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(n == null ? 'Notiță nouă' : 'Editează notița'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: title,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Titlu'),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Introdu un titlu' : null,
                  ),
                  TextField(
                    controller: body,
                    decoration: const InputDecoration(labelText: 'Conținut'),
                    minLines: 4,
                    maxLines: 10,
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Anulează'),
          ),
          FilledButton(
            onPressed: () async {
              if (submitted || c.closing || c.blocked) return;
              if (!form.currentState!.validate()) return;
              submitted = true;
              final saved = c.putNote(
                Note(n?.id ?? c.id(), title.text.trim(), body.text),
              );
              Navigator.pop(ctx, true);
              await saved;
            },
            child: const Text('Salvează'),
          ),
        ],
      ),
    );
    title.dispose();
    body.dispose();
  }

  Future<bool> confirm(String title) async =>
      await safeDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: const Text('Această acțiune elimină elementul salvat.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Anulează'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Șterge'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> settings() async {
    await safeDialog<void>(
      context: context,
      builder: (_) => SettingsDialog(
        settings: UserSettings(sound: sound, tracking: tracking),
        preferences: preferences,
        initialError: preferencesError ?? c.error,
        dataError: () => c.error,
        onChanged: (value) {
          if (mounted) {
            setState(() {
              sound = value.sound;
              tracking = value.tracking;
              preferencesError = null;
            });
          }
        },
        onCloseApplication: closeApplication,
      ),
    );
    if (mounted) setState(() {});
  }

  Widget storageStatus() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(c.error!),
          if (!c.blocked && c.error!.startsWith('Salvarea a eșuat'))
            TextButton(
              onPressed: c.save,
              child: const Text('Reîncearcă salvarea'),
            ),
        ],
      ),
    ),
  );

  Widget taskCard(Task t) => Card(
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Checkbox(value: t.done, onChanged: (_) => c.complete(t)),
              Expanded(
                child: Text(
                  t.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    decoration: t.done ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Editează taskul',
                onPressed: () => editTask(t),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              '${['Scăzută', 'Normală', 'Ridicată'][t.priority]} • ${when(t.due)}${t.repeat == Repeat.none ? '' : ' • ${t.repeat == Repeat.daily ? 'Zilnic' : 'Săptămânal'}'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          if (t.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                t.description,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          Wrap(
            children: [
              if (!t.done)
                TextButton.icon(
                  onPressed: c.data.focus == null
                      ? () => c.startFocus(t)
                      : null,
                  icon: const Icon(Icons.timer_outlined),
                  label: const Text('Focus 25 min'),
                ),
              TextButton.icon(
                onPressed: () async {
                  if (await confirm('Ștergi taskul?')) await c.deleteTask(t);
                },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Șterge'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  Widget alarmCard() {
    final t = c.task(c.data.queue.first);
    if (t == null) return const SizedBox.shrink();
    return Card(
      color: const Color(0xFF352755),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Alarmă • ${c.data.queue.length}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(t.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            Wrap(
              children: [
                TextButton(
                  onPressed: () => c.complete(t),
                  child: const Text('Finalizează'),
                ),
                TextButton(
                  onPressed: () => c.snooze(t),
                  child: const Text('Amână 10 minute'),
                ),
                TextButton(
                  onPressed: () async {
                    await togglePanel(true);
                    await editTask(t);
                  },
                  child: const Text('Deschide taskul'),
                ),
                TextButton(
                  onPressed: () => c.dismiss(t),
                  child: const Text('Închide notificarea'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget focusCard() {
    final s = c.data.focus!;
    final total = s.isBreak ? 300 : 1500;
    final progress = total > 0
        ? (1.0 - s.remaining / total).clamp(0.0, 1.0)
        : 1.0;
    final taskTitle = c.task(s.taskId)?.title ?? 'Task';
    final mins = s.remaining ~/ 60;
    final secs = (s.remaining % 60).toString().padLeft(2, '0');
    return Card(
      color: s.isBreak ? const Color(0xFF1A3A2A) : const Color(0xFF1A1A3A),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  s.isBreak ? Icons.coffee_outlined : Icons.timer_outlined,
                  color: s.isBreak
                      ? const Color(0xFF4CAF50)
                      : const Color(0xFF9B78FA),
                  size: 18,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.isBreak ? 'Pauză • $taskTitle' : 'Focus • $taskTitle',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 100,
                    height: 100,
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 8,
                      backgroundColor: Colors.white12,
                      color: s.isBreak
                          ? const Color(0xFF4CAF50)
                          : const Color(0xFF9B78FA),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$mins:$secs',
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      if (s.paused && s.remaining > 0)
                        const Text(
                          'PAUZĂ',
                          style: TextStyle(
                            fontSize: 10,
                            letterSpacing: 1.5,
                            color: Colors.orange,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (s.recovery) ...[
              const SizedBox(height: 8),
              const Text(
                'Sesiune recuperată după repornire. Reia sau încheie sesiunea.',
                style: TextStyle(color: Colors.orange, fontSize: 12),
              ),
            ],
            if (s.remaining == 0 && !s.isBreak) ...[
              const SizedBox(height: 8),
              const Text(
                'Sesiunea de focus s-a încheiat!',
                style: TextStyle(
                  color: Color(0xFF9B78FA),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: [
                if (s.remaining > 0)
                  TextButton.icon(
                    onPressed: c.pauseFocus,
                    icon: Icon(
                      s.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                      size: 16,
                    ),
                    label: Text(s.paused ? 'Reia' : 'Pauză'),
                  ),
                TextButton.icon(
                  onPressed: c.stopFocus,
                  icon: const Icon(Icons.stop_rounded, size: 16),
                  label: const Text('Oprește'),
                ),
                if (s.remaining == 0 && !s.isBreak) ...[
                  TextButton.icon(
                    onPressed: () async {
                      final t = c.task(s.taskId);
                      await c.stopFocus();
                      if (t != null) await c.complete(t);
                    },
                    icon: const Icon(Icons.check_circle_outline, size: 16),
                    label: const Text('Confirmă finalizarea'),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final t = c.task(s.taskId);
                      await c.stopFocus();
                      if (t != null) await c.startFocus(t, isBreak: true);
                    },
                    icon: const Icon(Icons.coffee_outlined, size: 16),
                    label: const Text('Pauză 5 min'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget todayView() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Bună, ${widget.username}',
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 6),
      Text(
        '${c.dailyDone} din ${c.daily.length} taskuri finalizate astăzi',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 4),
      ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: LinearProgressIndicator(
          value: c.daily.isEmpty ? 0 : c.dailyDone / c.daily.length,
          minHeight: 5,
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 5,
        runSpacing: 5,
        children: [
          ActionChip(
            avatar: const Icon(Icons.add, size: 14),
            label: const Text('Task nou', style: TextStyle(fontSize: 11)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: () => editTask(),
          ),
          ActionChip(
            avatar: const Icon(Icons.note_add_outlined, size: 14),
            label: const Text('Notiță', style: TextStyle(fontSize: 11)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: () => editNote(),
          ),
          ActionChip(
            avatar: const Icon(Icons.alarm_add, size: 14),
            label: const Text('Alarmă', style: TextStyle(fontSize: 11)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: () async {
              final t = Task(
                id: c.id(),
                title: '',
                due: c.clock(),
                alarm: c.clock(),
              );
              await editTask(t);
            },
          ),
          ActionChip(
            avatar: const Icon(Icons.timer_outlined, size: 14),
            label: const Text('Focus', style: TextStyle(fontSize: 11)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: () {
              final firstTask = c.data.tasks.cast<Task?>().firstWhere(
                (t) => t?.done == false,
                orElse: () => null,
              );
              if (firstTask != null) c.startFocus(firstTask);
            },
          ),
          ActionChip(
            avatar: const Icon(Icons.today, size: 14),
            label: const Text('Scadente azi', style: TextStyle(fontSize: 11)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: () {
              setState(() {
                tab = 1;
                done = false;
                query = '';
              });
            },
          ),
          ActionChip(
            avatar: const Icon(Icons.warning_amber_rounded, size: 14),
            label: const Text('Întârziate', style: TextStyle(fontSize: 11)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: () {
              setState(() {
                tab = 1;
                done = false;
                query = '';
              });
            },
          ),
          ActionChip(
            avatar: const Icon(Icons.check_circle_outline, size: 14),
            label: const Text('Finalizate', style: TextStyle(fontSize: 11)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: () {
              setState(() {
                tab = 1;
                done = true;
                query = '';
              });
            },
          ),
          ActionChip(
            avatar: const Icon(Icons.list_alt, size: 14),
            label: const Text('Toate', style: TextStyle(fontSize: 11)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: () {
              setState(() {
                tab = 1;
                done = null;
                query = '';
              });
            },
          ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        'Următoarea alarmă: ${c.nextAlarm == null ? 'niciuna' : '${c.nextAlarm!.title} • ${when(c.nextAlarm!.alarm)}'}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 12),
      Text('Întârziate', style: Theme.of(context).textTheme.titleSmall),
      ...c.overdue.map(taskCard),
      const SizedBox(height: 10),
      Text('Scadente astăzi', style: Theme.of(context).textTheme.titleSmall),
      if (c.overdue.any((t) => c.today(t.due)))
        const Text('Taskurile depășite astăzi sunt în lista de mai sus.'),
      ...c.upcomingToday.map(taskCard),
      const SizedBox(height: 16),
      Text('Finalizate', style: Theme.of(context).textTheme.titleLarge),
      ...c.completedDaily.map(taskCard),
      if (c.daily.isEmpty && c.overdue.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('O zi cu loc pentru ideile tale. Adaugă primul task.'),
        ),
    ],
  );
  Widget tasksView() => Column(
    children: [
      TextField(
        key: const ValueKey('task-search'),
        decoration: const InputDecoration(
          labelText: 'Caută taskuri',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (v) => setState(() => query = v),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('Active'),
            selected: done == false,
            onSelected: (_) => setState(() => done = false),
          ),
          ChoiceChip(
            label: const Text('Finalizate'),
            selected: done == true,
            onSelected: (_) => setState(() => done = true),
          ),
          ChoiceChip(
            label: const Text('Toate'),
            selected: done == null,
            onSelected: (_) => setState(() => done = null),
          ),
          FilledButton.icon(
            onPressed: () => editTask(),
            icon: const Icon(Icons.add),
            label: const Text('Task nou'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (c.filtered(query, done: done).isEmpty)
        const Text('Niciun task în această listă.'),
      ...c.filtered(query, done: done).map(taskCard),
    ],
  );
  Widget notesView() {
    final filtered = c.data.notes
        .where(
          (n) => '${n.title} ${n.content}'.toLowerCase().contains(
            noteQuery.toLowerCase(),
          ),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('note-search'),
          decoration: const InputDecoration(
            labelText: 'Caută notițe',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => noteQuery = v),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => editNote(),
          icon: const Icon(Icons.add),
          label: const Text('Notiță nouă'),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text('Nicio notiță găsită.', textAlign: TextAlign.center),
          ),
        ...filtered.map(
          (n) => Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.sticky_note_2_outlined,
                        size: 16,
                        color: Color(0xFF9B78FA),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          n.title,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  if (n.content.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      n.content,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: Colors.white70),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        onPressed: () => editNote(n),
                        icon: const Icon(Icons.edit_outlined, size: 14),
                        label: const Text('Editează'),
                      ),
                      TextButton.icon(
                        onPressed: () => noteToTask(n),
                        icon: const Icon(Icons.task_alt_outlined, size: 14),
                        label: const Text('Transformă în task'),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          if (await confirm('Ștergi notița?')) {
                            await c.deleteNote(n);
                          }
                        },
                        icon: const Icon(Icons.delete_outline, size: 14),
                        label: const Text('Șterge'),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget focusView() {
    final activeTasks = c.data.tasks.where((t) => !t.done).toList();
    final focusFiltered = activeTasks
        .where(
          (t) => '${t.title} ${t.description}'.toLowerCase().contains(
            focusQuery.toLowerCase(),
          ),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.data.focus != null) ...[
          focusCard(),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 8),
          Text(
            'Sesiune activă în desfășurare',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: Colors.white38),
            textAlign: TextAlign.center,
          ),
        ] else ...[
          Card(
            color: const Color(0xFF1A1A2E),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const Icon(
                    Icons.timer_outlined,
                    size: 48,
                    color: Color(0xFF9B78FA),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Sesiune Focus',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '25 de minute de concentrare intensă',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Colors.white54),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('focus-task-search'),
            decoration: const InputDecoration(
              labelText: 'Caută task pentru focus',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => focusQuery = v),
          ),
          const SizedBox(height: 12),
          if (activeTasks.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Nu ai taskuri active. Adaugă un task mai întâi.',
                textAlign: TextAlign.center,
              ),
            )
          else if (focusFiltered.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Niciun task corespunde căutării.',
                textAlign: TextAlign.center,
              ),
            )
          else
            ...focusFiltered.map(
              (t) => Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: [
                      Colors.blue.shade900,
                      Colors.purple.shade900,
                      Colors.red.shade900,
                    ][t.priority],
                    child: Text(
                      ['S', 'N', 'R'][t.priority],
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  title: Text(
                    t.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: t.description.isNotEmpty
                      ? Text(
                          t.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : null,
                  trailing: FilledButton.icon(
                    onPressed: () => c.startFocus(t),
                    icon: const Icon(Icons.play_arrow_rounded, size: 16),
                    label: const Text('Start Focus'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF9B78FA),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeFocus(
      excluding: c.closing,
      child: AbsorbPointer(
        absorbing: c.closing,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeInOutCubic,
          switchOutCurve: Curves.easeInOutCubic,
          child: KeyedSubtree(
            key: ValueKey<bool>(panel),
            child: buildContent(context),
          ),
        ),
      ),
    );
  }

  Widget buildContent(BuildContext context) {
    if (!c.loaded) {
      return const Material(
        color: Colors.transparent,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (!panel) {
      return Material(
        color: Colors.transparent,
        child: SingleChildScrollView(
          child: Column(
            children: [
              if (c.error != null) storageStatus(),
              if (preferencesError != null)
                Text(
                  preferencesError!,
                  style: const TextStyle(color: Colors.orange),
                ),
              if (c.data.queue.isNotEmpty) alarmCard(),
              if (c.summary != null)
                Card(
                  child: ListTile(
                    title: Text(c.summary!),
                    trailing: IconButton(
                      tooltip: 'Închide rezumatul',
                      onPressed: () {
                        c.summary = null;
                        update();
                      },
                      icon: const Icon(Icons.close),
                    ),
                  ),
                ),
              if (c.data.focus != null &&
                  (c.data.focus!.recovery || c.data.focus!.remaining == 0))
                TextButton.icon(
                  onPressed: () => togglePanel(true),
                  icon: const Icon(Icons.timer_outlined, size: 14),
                  label: const Text('Sesiune focus • deschide panoul'),
                ),
              if (feedingMessage != null)
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.elasticOut,
                  builder: (context, scale, child) {
                    return Transform.scale(scale: scale, child: child);
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF9B78FA),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black45,
                          blurRadius: 8,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Text(
                      feedingMessage!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              Text(
                'Salut, ${widget.username}!',
                style: const TextStyle(
                  color: Colors.white,
                  shadows: [Shadow(blurRadius: 4, color: Colors.black)],
                ),
              ),
              const SizedBox(height: 6),
              Stack(
                alignment: Alignment.center,
                children: [
                  Focus(
                    onKeyEvent: (node, event) {
                      if (event is KeyDownEvent &&
                          (event.logicalKey == LogicalKeyboardKey.enter ||
                              event.logicalKey == LogicalKeyboardKey.space)) {
                        togglePanel();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onHover: (event) {
                        if (tracking && mounted) {
                          setState(() {
                            _localMousePosition = event.localPosition;
                          });
                        }
                      },
                      onExit: (_) {
                        if (tracking && mounted) {
                          setState(() {
                            _localMousePosition = null;
                          });
                        }
                      },
                      child: GestureDetector(
                        onTap: () => togglePanel(),
                        onPanStart: (_) async {
                          if (widget.native) {
                            await desktop.drag();
                          }
                        },
                        onPanEnd: (_) async {
                          if (widget.native) {
                            await desktop.show(
                              panel: false,
                              notification: notice,
                            );
                          }
                        },
                        child: Tooltip(
                          message: 'Click pentru panou • trage pentru mutare',
                          child: MascotImage(
                            key: mascotKey,
                            mood: mood,
                            width: 180,
                            height: 220,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (isFeeding) ...[
                    Positioned(
                      right: 15,
                      bottom: 40,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.0, end: 1.0),
                        duration: const Duration(milliseconds: 700),
                        builder: (context, value, child) {
                          return Transform.translate(
                            offset: Offset(-value * 35, -value * 80),
                            child: Opacity(
                              opacity: (1.0 - value).clamp(0.0, 1.0),
                              child: const Text(
                                '🌻',
                                style: TextStyle(fontSize: 22),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Positioned(
                      right: 40,
                      bottom: 25,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.0, end: 1.0),
                        duration: const Duration(milliseconds: 900),
                        builder: (context, value, child) {
                          return Transform.translate(
                            offset: Offset(-value * 55, -value * 100),
                            child: Opacity(
                              opacity: (1.0 - value).clamp(0.0, 1.0),
                              child: const Text(
                                '🌾',
                                style: TextStyle(fontSize: 18),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  Positioned(
                    right: 0,
                    bottom: 8,
                    child: Tooltip(
                      message: 'Hrănește-l pe Grigoraș cu semințe 🌻',
                      child: InkWell(
                        onTap: feedMascot,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2A2240),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF9B78FA),
                              width: 1.5,
                            ),
                            boxShadow: const [
                              BoxShadow(color: Colors.black45, blurRadius: 4),
                            ],
                          ),
                          child: const Text(
                            '🌻',
                            style: TextStyle(fontSize: 20),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  MascotImage(
                    key: const ValueKey('panel-mascot'),
                    mood: mood,
                    width: 60,
                    height: 70,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Grigoraș',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Setări',
                    onPressed: settings,
                    icon: const Icon(Icons.settings_outlined),
                  ),
                  IconButton(
                    tooltip: 'Înapoi la mascotă',
                    onPressed: () => togglePanel(false),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (c.error != null) storageStatus(),
                    if (preferencesError != null)
                      Text(
                        preferencesError!,
                        style: const TextStyle(color: Colors.orange),
                      ),
                    if (c.blocked)
                      const Text(
                        'Editarea este oprită pentru a proteja fișierele existente.',
                      )
                    else ...[
                      if (c.summary != null)
                        Card(
                          child: ListTile(
                            title: Text(c.summary!),
                            trailing: IconButton(
                              tooltip: 'Închide rezumatul',
                              onPressed: () {
                                c.summary = null;
                                update();
                              },
                              icon: const Icon(Icons.close),
                            ),
                          ),
                        ),
                      if (c.data.queue.isNotEmpty) alarmCard(),
                      if (c.data.focus != null && tab != 3) focusCard(),
                      if (tab == 0)
                        todayView()
                      else if (tab == 1)
                        tasksView()
                      else if (tab == 2)
                        notesView()
                      else
                        focusView(),
                    ],
                  ],
                ),
              ),
            ),
            Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.only(bottom: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                  child: Container(
                    height: 33,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C1B22).withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                        width: 1,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black45,
                          blurRadius: 8,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: _buildTaskbarTab(
                            0,
                            Icons.today_outlined,
                            'Astăzi',
                          ),
                        ),
                        const SizedBox(width: 2),
                        Flexible(
                          child: _buildTaskbarTab(
                            1,
                            Icons.checklist,
                            'Taskuri',
                          ),
                        ),
                        const SizedBox(width: 2),
                        Flexible(
                          child: _buildTaskbarTab(2, Icons.notes, 'Notițe'),
                        ),
                        const SizedBox(width: 2),
                        Flexible(
                          child: _buildTaskbarTab(
                            3,
                            Icons.timer_outlined,
                            'Focus',
                          ),
                        ),
                        const SizedBox(width: 2),
                        Flexible(
                          child: _buildTaskbarTab(
                            4,
                            Icons.alarm_outlined,
                            'Alarme',
                            customTap: () {
                              setState(() {
                                tab = 1;
                                query = 'alarm';
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 2),
                        Flexible(
                          child: _buildTaskbarTab(
                            5,
                            Icons.add_task,
                            'Adaugă',
                            customTap: () {
                              editTask();
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
