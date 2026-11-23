import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../controllers/app_controller.dart';
import '../services/alarm_audio_service.dart';
import '../services/alarm_wake_service.dart';
import '../models/app_data.dart';
import '../repositories/local_repository.dart';
import '../services/windows_access.dart';
import '../services/user_preferences_services.dart';
import 'settings_dialog.dart';
import 'compact_input_region.dart';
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
    this.stopAlarmSound,
    this.onExit,
  });
  final String username;
  final AppController? controller;
  final bool native;
  final UserPreferencesServices? preferences;
  final Future<void> Function()? playAlarmSound;
  final Future<void> Function()? stopAlarmSound;
  final Future<void> Function()? onExit;
  @override
  State<Companion> createState() => _CompanionState();
}

class _CompanionState extends State<Companion> with WindowListener {
  late AppController c;
  int dialogDepth = 0, walkRequest = 0;
  bool walking = false, choosingDestination = false;
  double walkingDirection = 1;
  bool panel = false, sound = true, tracking = true, transition = false;
  int tab = 0;
  bool? done = false;
  final taskSearchController = TextEditingController();
  String query = '';
  String taskScope = 'Toate';
  String noteQuery = '';
  String focusQuery = '';
  final desktop = DesktopWindowService();
  final mascotKey = GlobalKey();
  final feedKey = GlobalKey();
  Offset? _localMousePosition;
  String? feedingMessage;
  Timer? feedingTimer;
  bool isFeeding = false;
  bool notice = false;
  FocusSession? soundedFocus;
  String? preferencesError, movementError;
  bool preferencesLoaded = false, closing = false;
  late final UserPreferencesServices preferences;
  late final AlarmAudioService audio;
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
          alarmWake: widget.native ? AlarmWakeService() : null,
        );
    preferences = widget.preferences ?? UserPreferencesServices();
    audio = AlarmAudioService(
      startLoop:
          widget.playAlarmSound ??
          () =>
              NativeWindowsAccess.channel.invokeMethod<void>('startAlarmSound'),
      stop:
          widget.stopAlarmSound ??
          () async {
            if (widget.native) {
              await NativeWindowsAccess.channel.invokeMethod<void>(
                'stopAlarmSound',
              );
            }
          },
      playOnce:
          widget.playAlarmSound ??
          () => NativeWindowsAccess.channel.invokeMethod<void>(
            'playNotificationSound',
          ),
      onError: (error) {
        if (!mounted) return;
        setState(
          () => preferencesError = error is MissingPluginException
              ? 'Sunetul necesită repornirea completă a aplicației, inclusiv componenta Windows.'
              : 'Sunetul nu a putut fi redat. Verifică ieșirea audio și volumul Windows.',
        );
      },
    );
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

  Future<bool> closeApplication() async {
    if (closing) return false;
    closing = true;
    try {
      await stopWalking();
      final dataSaved = c.prepareToClose();
      await preferences.prepareToClose();
      if (!await dataSaved) {
        preferences.cancelClose();
        return false;
      }
      audio.sync(null, enabled: false);
      await audio.settled;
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
    audio.sync(
      first,
      enabled: sound && (widget.native || widget.playAlarmSound != null),
    );
    final session = c.data.focus;
    if (session == null) soundedFocus = null;
    if (session != null &&
        session.remaining == 0 &&
        !identical(session, soundedFocus)) {
      soundedFocus = session;
      if (first == null &&
          sound &&
          (widget.native || widget.playAlarmSound != null)) {
        audio.notification();
      }
    }
    final nextNotice = c.data.queue.isNotEmpty || c.summary != null;
    if (nextNotice && (walking || choosingDestination)) {
      desktop.cancelMovement();
      walking = false;
    }
    if (choosingDestination) {
      setState(() {});
      return;
    }
    if (widget.native && !panel && !transition && nextNotice != notice) {
      desktop.show(panel: false, notification: nextNotice);
    }
    notice = nextNotice;
    setState(() {});
  }

  @override
  void dispose() {
    audio.dispose();
    walkRequest++;
    desktop.cancelMovement();
    feedingTimer?.cancel();
    taskSearchController.dispose();
    if (widget.native) {
      CompactInputRegion.reset().catchError((Object _) {});
      windowManager.removeListener(this);
      windowManager.setPreventClose(false);
    }
    c.removeListener(update);
    if (widget.controller == null) c.dispose();
    super.dispose();
  }

  Future<void> stopWalking() async {
    walkRequest++;
    walking = false;
    choosingDestination = false;
    if (widget.native) await desktop.stopMovement();
  }

  Future<void> selectWalkingDestination() async {
    if (!widget.native ||
        panel ||
        choosingDestination ||
        transition ||
        c.closing) {
      return;
    }
    final request = ++walkRequest;
    final reduced = MediaQuery.disableAnimationsOf(context);
    setState(() {
      choosingDestination = true;
      walking = false;
      movementError = null;
    });
    bool current() => mounted && request == walkRequest;
    try {
      if (notice || c.data.queue.isNotEmpty || c.summary != null) {
        await desktop.stopMovement();
        await desktop.drag();
      } else {
        await desktop.dragToWalk(
          reducedMotion: reduced,
          onNativeUnavailable: () {
            if (current()) {
              movementError = 'Mersul necesită repornirea completă a aplicației. Mutarea simplă funcționează în continuare.';
            }
          },
          onPreviewChanged: (value) {
            if (current()) setState(() => choosingDestination = value);
          },
          onStep: (direction, active) {
            if (!current()) return;
            setState(() {
              walking = active;
              if (direction.dx.abs() > 0.01) {
                walkingDirection = direction.dx.sign;
              }
            });
          },
        );
      }
    } catch (_) {
      if (current()) {
        movementError = 'Nu am putut termina deplasarea. Încearcă din nou să tragi mascota.';
      }
    } finally {
      if (current()) {
        setState(() {
          walking = false;
          choosingDestination = false;
        });
        update();
      }
    }
  }

  void feedMascot() {
    if (c.closing) return;
    feedingTimer?.cancel();
    c.feed();
    setState(() {
      feedingMessage = 'Mulțumesc pentru semințe!';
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
      await stopWalking();
      if (widget.native) {
        await CompactInputRegion.reset();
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

  void selectTab(int index) => setState(() {
    tab = index;
    query = '';
    taskSearchController.clear();
    noteQuery = '';
    focusQuery = '';
    taskScope = 'Toate';
  });

  List<Task> get visibleTasks => c.filtered(query, done: done).where((t) {
    switch (taskScope) {
      case 'Cu alarmă':
        return t.alarm != null;
      case 'Scadente azi':
        return c.today(t.due);
      case 'Întârziate':
        return c.isOverdue(t);
      default:
        return true;
    }
  }).toList();

  Widget section(String title, List<Task> tasks, String empty) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              '${tasks.length}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (tasks.isEmpty)
          Text(empty, style: Theme.of(context).textTheme.bodySmall)
        else
          ...tasks.map(taskCard),
      ],
    ),
  );

  String get mascotMessage {
    if (choosingDestination) return 'Eliberează-mă unde vrei să merg.';
    if (walking) return 'Vin acolo! Click pe mine ca să mă opresc.';
    if (c.data.queue.isNotEmpty) return 'Ai un task care te așteaptă.';
    if (c.celebration?.isAfter(c.clock()) ?? false) {
      return 'Bravo! Încă un task finalizat.';
    }
    final focus = c.data.focus;
    if (focus != null) {
      if (focus.remaining == 0) {
        return focus.isBreak
            ? 'Pauza s-a încheiat.'
            : 'Ai terminat sesiunea de focus.';
      }
      if (focus.recovery) return 'Ai o sesiune salvată. Reia când ești gata.';
      if (focus.paused) return 'Sesiunea este în pauză.';
      return focus.isBreak
          ? 'E timpul pentru o pauză.'
          : 'Spor la lucru, ${widget.username}!';
    }
    if (c.fedUntil?.isAfter(c.clock()) ?? false) {
      return 'Semințele au fost delicioase. Mulțumesc!';
    }
    if (c.greetingUntil.isAfter(c.clock())) return 'Salut, ${widget.username}!';
    if (c.daily.isNotEmpty && c.dailyDone == c.daily.length) {
      return 'Ai terminat taskurile zilei. Bravo!';
    }
    return 'Sunt aici, ${widget.username}. Click pentru panou.';
  }

  MascotMood get mood {
    if (walking && c.data.queue.isEmpty) {
      return walkingDirection < 0 ? MascotMood.left : MascotMood.right;
    }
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
    return MascotStateService().resolve(
      alarm: c.data.queue.isNotEmpty,
      celebration: c.celebration?.isAfter(c.clock()) ?? false,
      focus:
          c.data.focus != null &&
          !c.data.focus!.paused &&
          !c.data.focus!.isBreak,
      greeting: c.loaded && c.greetingUntil.isAfter(c.clock()),
      idle: c.idle,
      allDone: c.daily.isNotEmpty && c.dailyDone == c.daily.length,
      cursor: cursor,
      fed: c.fedUntil?.isAfter(c.clock()) ?? false,
    );
  }

  Future<T?> safeDialog<T>({
    required BuildContext context,
    required WidgetBuilder builder,
  }) async {
    final navigator = Navigator.of(context);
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
    dialogDepth++;
    try {
      if (widget.native) await CompactInputRegion.reset();
      if (!mounted) return null;
      final result = await navigator.push(route);
      await route.completed;
      return result;
    } finally {
      dialogDepth--;
      if (mounted) setState(() {});
    }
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
                    const SizedBox(height: 16),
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
                    const SizedBox(height: 16),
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
                  const SizedBox(height: 16),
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
        initialError: preferencesError ?? c.error ?? c.alarmScheduleError,
        dataError: () => c.error,
        onChanged: (value) {
          if (mounted) {
            setState(() {
              sound = value.sound;
              tracking = value.tracking;
              preferencesError = null;
            });
            update();
          }
        },
        onCloseApplication: closeApplication,
        onTestSound: () async {
          audio.notification();
          await audio.settled;
        },
      ),
    );
    if (mounted) setState(() {});
  }

  Widget movementStatus() => Padding(
    padding: const EdgeInsets.all(8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            movementError!,
            style: const TextStyle(color: Colors.orange),
          ),
        ),
        IconButton(
          tooltip: 'Ascunde mesajul de deplasare',
          onPressed: () => setState(() => movementError = null),
          icon: const Icon(Icons.close, size: 18),
        ),
      ],
    ),
  );

  Widget scheduledAlarmStatus() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            c.alarmScheduleError!,
            style: const TextStyle(color: Colors.orange),
          ),
          TextButton(
            onPressed: c.syncScheduledAlarms,
            child: const Text('Reîncearcă programarea alarmelor'),
          ),
        ],
      ),
    ),
  );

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

  Widget taskCard(Task t) {
    final metadata = [
      if (t.priority != 1)
        'Prioritate ${t.priority == 0 ? 'scăzută' : 'ridicată'}',
      if (t.due != null) 'Termen: ${when(t.due)}',
      if (t.alarm != null)
        '${t.alarmHandled ? 'Alarmă închisă' : 'Alarmă'}: ${when(t.alarm)}',
      if (t.repeat != Repeat.none)
        t.repeat == Repeat.daily ? 'Zilnic' : 'Săptămânal',
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(
                  semanticLabel: t.done
                      ? 'Redeschide ${t.title}'
                      : 'Finalizează ${t.title}',
                  value: t.done,
                  onChanged: (_) => c.complete(t),
                ),
                Expanded(
                  child: Text(
                    t.title,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      decoration: t.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Acțiuni task',
                  icon: const Icon(Icons.more_horiz),
                  onSelected: (action) async {
                    if (action == 'edit') {
                      await editTask(t);
                    } else if (await confirm('Ștergi taskul?')) {
                      await c.deleteTask(t);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Editează')),
                    PopupMenuItem(value: 'delete', child: Text('Șterge')),
                  ],
                ),
              ],
            ),
            if (metadata.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  metadata.join(' • '),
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
            if (!t.done)
              TextButton.icon(
                onPressed: c.data.focus == null
                    ? () => c.startFocus(t)
                    : openFocus,
                icon: const Icon(Icons.timer_outlined),
                label: Text(
                  c.data.focus == null ? 'Focus 25 min' : 'Vezi sesiunea focus',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget alarmCard() {
    final t = c.task(c.data.queue.first);
    if (t == null) return const SizedBox.shrink();
    return Card(
      color: const Color(0xFF383023),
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

  Future<void> openFocus() async {
    selectTab(3);
    await togglePanel(true);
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
      color: s.isBreak ? const Color(0xFF1A3A2A) : const Color(0xFF222225),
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
                      : const Color(0xFFE8B86D),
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
                          : const Color(0xFFE8B86D),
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
                'Sesiunea de focus s-a încheiat. Taskul rămâne activ până confirmi finalizarea.',
                style: TextStyle(
                  color: Color(0xFFE8B86D),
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
                  label: Text(
                    s.remaining == 0
                        ? s.isBreak
                              ? 'Încheie pauza'
                              : 'Încheie fără finalizare'
                        : 'Oprește',
                  ),
                ),
                if (s.remaining == 0 && !s.isBreak) ...[
                  TextButton.icon(
                    onPressed: () => c.finishFocus(completeTask: true),
                    icon: const Icon(Icons.check_circle_outline, size: 16),
                    label: const Text('Confirmă finalizarea'),
                  ),
                  TextButton.icon(
                    onPressed: () => c.finishFocus(takeBreak: true),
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
        style: Theme.of(context).textTheme.headlineSmall
            ?.copyWith(fontWeight: FontWeight.w600),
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
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: () => editTask(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Task nou'),
          ),
          OutlinedButton.icon(
            onPressed: () => editNote(),
            icon: const Icon(Icons.note_add_outlined, size: 18),
            label: const Text('Notiță'),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        'Următoarea alarmă: ${c.nextAlarm == null ? 'niciuna' : '${c.nextAlarm!.title} • ${when(c.nextAlarm!.alarm)}'}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      section('Întârziate', c.overdue, 'Niciun task întârziat.'),
      section(
        'Scadente astăzi',
        c.upcomingToday,
        'Niciun alt task scadent astăzi.',
      ),
      section(
        'Finalizate',
        c.completedDaily,
        'Taskurile finalizate astăzi apar aici.',
      ),
      if (c.daily.isEmpty && c.overdue.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('O zi cu loc pentru ideile tale. Adaugă primul task.'),
        ),
    ],
  );
  Widget tasksView() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LayoutBuilder(
        builder: (context, constraints) {
          final title = Text(
            'Taskurile tale',
            style: Theme.of(context).textTheme.titleLarge,
          );
          final add = FilledButton.icon(
            onPressed: () => editTask(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Task nou'),
          );
          if (constraints.maxWidth >=
              340 * MediaQuery.textScalerOf(context).scale(1)) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [title, add],
            );
          }
          return Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [title, add],
          );
        },
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('task-search'),
        controller: taskSearchController,
        decoration: InputDecoration(
          labelText: 'Caută taskuri',
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          prefixIcon: const Icon(Icons.search),
          suffixIcon: PopupMenuButton<String>(
            tooltip: 'Filtrează taskurile',
            icon: Icon(
              Icons.filter_list,
              color: taskScope == 'Toate'
                  ? null
                  : Theme.of(context).colorScheme.primary,
            ),
            onSelected: (value) => setState(() => taskScope = value),
            itemBuilder: (_) => [
              for (final value in [
                'Toate',
                'Scadente azi',
                'Întârziate',
                'Cu alarmă',
              ])
                CheckedPopupMenuItem(
                  value: value,
                  checked: taskScope == value,
                  child: Text(value == 'Toate' ? 'Fără filtru' : value),
                ),
            ],
          ),
        ),
        onChanged: (v) => setState(() => query = v),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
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
          if (taskScope != 'Toate')
            InputChip(
              label: Text(taskScope),
              onDeleted: () => setState(() => taskScope = 'Toate'),
              deleteButtonTooltipMessage: 'Elimină filtrul',
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (visibleTasks.isEmpty) ...[
        const Text('Niciun task în această listă.'),
        if (query.isNotEmpty || taskScope != 'Toate' || done != false)
          TextButton(
            onPressed: () => setState(() {
              query = '';
              taskSearchController.clear();
              taskScope = 'Toate';
              done = false;
            }),
            child: const Text('Resetează căutarea și filtrele'),
          ),
      ],
      ...visibleTasks.map(taskCard),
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
        Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Notițele tale',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            FilledButton.icon(
              onPressed: () => editNote(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Notiță nouă'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('note-search'),
          decoration: const InputDecoration(
            labelText: 'Caută notițe',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => noteQuery = v),
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              noteQuery.isEmpty
                  ? 'Păstrează aici idei și detalii. Creează prima notiță.'
                  : 'Nicio notiță găsită. Încearcă altă căutare.',
              textAlign: TextAlign.center,
            ),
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
                        color: Color(0xFFE8B86D),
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
    final activeTasks = c.filtered('', done: false);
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
            c.data.focus!.remaining == 0
                ? 'Alege ce vrei să faci în continuare.'
                : c.data.focus!.paused
                ? 'Sesiune în pauză'
                : 'Sesiune activă în desfășurare',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: const Color(0xFFBDBBC2)),
            textAlign: TextAlign.center,
          ),
        ] else ...[
          Text(
            'Alege un task pentru focus',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            '25 de minute de concentrare, apoi o pauză opțională de 5 minute.',
            style: Theme.of(context).textTheme.bodySmall,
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
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.title,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      if (t.description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          t.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => c.startFocus(t),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('Start Focus'),
                      ),
                    ],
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
          child: CompactInputRegion(
            mascotKey: mascotKey,
            feedKey: feedKey,
            mascotAsset: mood.asset,
            active: () =>
                widget.native &&
                mounted &&
                !panel &&
                !transition &&
                dialogDepth == 0,
            child: Column(
              children: [
                if (c.error != null) storageStatus(),
                if (c.alarmScheduleError != null) scheduledAlarmStatus(),
                if (movementError != null) movementStatus(),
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
                    onPressed: openFocus,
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
                        color: const Color(0xFFE8B86D),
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
                  mascotMessage,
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
                              _localMousePosition = event.position;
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
                          onPanStart: (_) => selectWalkingDestination(),
                          child: Semantics(
                            label: 'Click pentru panou; trage și eliberează pentru mers',
                            child: MascotImage(
                              key: mascotKey,
                              mood: mood,
                              walking: walking,
                              walkingDirection: walkingDirection,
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
                      child: Semantics(
                        label: 'Hrănește-l pe Grigoraș cu semințe',
                        child: InkWell(
                          key: feedKey,
                          onTap: feedMascot,
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF302B24),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFFE8B86D),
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
        ),
      );
    }
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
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
                    width: 44,
                    height: 48,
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
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (c.error != null) storageStatus(),
                        if (c.alarmScheduleError != null)
                          scheduledAlarmStatus(),
                        if (movementError != null) movementStatus(),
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
                          if (c.data.focus != null && tab != 3)
                            Card(
                              child: ListTile(
                                leading: const Icon(Icons.timer_outlined),
                                title: Text(
                                  '${c.data.focus!.isBreak ? 'Pauză' : 'Focus'} • ${c.data.focus!.remaining ~/ 60}:${(c.data.focus!.remaining % 60).toString().padLeft(2, '0')}',
                                ),
                                subtitle: Text(
                                  c.data.focus!.recovery
                                      ? 'Sesiune recuperată • reia sau încheie'
                                      : c.data.focus!.remaining == 0
                                      ? 'Sesiune încheiată • vezi opțiunile'
                                      : c.data.focus!.paused
                                      ? 'Sesiune în pauză'
                                      : 'Sesiune în desfășurare',
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => selectTab(3),
                              ),
                            ),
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
              ),
            ),
            NavigationBar(
              height: 68,
              selectedIndex: tab,
              onDestinationSelected: selectTab,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.today_outlined),
                  label: 'Astăzi',
                ),
                NavigationDestination(
                  icon: Icon(Icons.checklist),
                  label: 'Taskuri',
                ),
                NavigationDestination(
                  icon: Icon(Icons.notes_outlined),
                  label: 'Notițe',
                ),
                NavigationDestination(
                  icon: Icon(Icons.timer_outlined),
                  label: 'Focus',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
