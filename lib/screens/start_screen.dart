import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:screen_retriever/screen_retriever.dart';

import '../services/user_preferences_services.dart';
import '../widgets/grigoras_mascot.dart';
import '../widgets/companion.dart';
import '../services/desktop_window_service.dart';

class StartScreen extends StatefulWidget {
  const StartScreen({
    super.key,
    this.preferences,
    this.prepareDesktop,
    this.companionBuilder,
    this.alarmWake = false,
  });
  final UserPreferencesServices? preferences;
  final bool alarmWake;
  final Future<void> Function()? prepareDesktop;
  final Widget Function(String)? companionBuilder;

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  late final UserPreferencesServices _userPreferencesService;
  String? username;
  final TextEditingController nameController = TextEditingController();
  bool sessionStarted = false, loadingName = true, starting = false;
  String? nameError, startupError;

  @override
  void initState() {
    super.initState();
    _userPreferencesService = widget.preferences ?? UserPreferencesServices();
    loadUserName();
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  Future<void> loadUserName() async {
    try {
      final savedName = await _userPreferencesService.getUserName();
      if (!mounted) return;
      setState(() {
        username = savedName;
        nameController.text = savedName ?? '';
      });
      if (widget.alarmWake) {
        await (widget.prepareDesktop?.call() ?? prepareDesktop());
        if (!mounted) return;
        setState(() {
          username = savedName ?? 'prietene';
          sessionStarted = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => startupError =
              'Numele salvat nu poate fi citit. Îl poți introduce din nou.',
        );
      }
    } finally {
      if (mounted) setState(() => loadingName = false);
    }
  }

  Future<void> startSession() async {
    if (starting || loadingName) return;
    if (nameController.text.trim().isEmpty) {
      setState(() => nameError = 'Introdu numele tău.');
      return;
    }
    setState(() {
      starting = true;
      nameError = null;
      startupError = null;
    });
    try {
      final name = await _userPreferencesService.saveUserName(
        nameController.text,
      );
      if (!mounted) return;
      if (name == null) throw StateError('Numele este obligatoriu.');
      await (widget.prepareDesktop?.call() ?? prepareDesktop());
      if (!mounted) return;
      setState(() {
        username = name;
        sessionStarted = true;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => startupError = 'Sesiunea nu a putut fi pornită. Verifică salvarea numelui și încearcă din nou.',
        );
      }
    } finally {
      if (mounted) setState(() => starting = false);
    }
  }

  Future<void> prepareDesktop() async {
    const mascotSize = Size(280, 320);

    final display = await screenRetriever.getPrimaryDisplay();

    final visiblePosition = display.visiblePosition ?? Offset.zero;

    final visibleSize = display.visibleSize ?? display.size;

    final position = Offset(
      visiblePosition.dx + visibleSize.width - mascotSize.width - 20,
      visiblePosition.dy + visibleSize.height - mascotSize.height - 20,
    );

    await windowManager.setAsFrameless();
    await windowManager.setResizable(true);
    await windowManager.setAlwaysOnTop(true);
    await windowManager.setSkipTaskbar(true);
    await windowManager.setBackgroundColor(Colors.transparent);

    final bounds = DesktopWindowService.fit(
      position & mascotSize,
      visiblePosition & visibleSize,
    );
    await windowManager.setSize(bounds.size);
    await windowManager.setPosition(bounds.topLeft);
  }

  @override
  Widget build(BuildContext context) {
    if (sessionStarted) {
      return buildMascot();
    }

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: buildFirstStart(),
    );
  }

  Widget buildMascot() {
    return widget.companionBuilder?.call(username ?? 'prietene') ??
        Companion(username: username ?? 'prietene');
  }

  Widget buildFirstStart() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: SizedBox(
          width: 340,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: MascotImage(width: 110, height: 120)),

              const SizedBox(height: 20),

              const Center(
                child: Text(
                  'Salut, eu sunt Grigoraș',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),

              const SizedBox(height: 8),

              const Center(
                child: Text(
                  'Taskuri, alarme, notițe și timp pentru concentrare. Totul rămâne pe calculatorul tău.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF9CA3AF),
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
              ),

              const SizedBox(height: 32),

              const Text(
                'Cum te numești?',
                style: TextStyle(
                  color: Color(0xFFD1D5DB),
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),

              const SizedBox(height: 8),

              TextField(
                controller: nameController,
                enabled: !loadingName && !starting,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => startSession(),
                onChanged: (_) {
                  if (nameError != null) setState(() => nameError = null);
                },
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Numele tău',
                  errorText: nameError,
                  hintStyle: const TextStyle(color: Color(0xFFBDBBC2)),

                  filled: true,
                  fillColor: const Color(0xFF1B1B1E),

                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 15,
                  ),

                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),

                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF77747E)),
                  ),

                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFFE8B86D),
                      width: 1.5,
                    ),
                  ),
                ),
              ),

              if (startupError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    startupError!,
                    style: const TextStyle(color: Colors.orange),
                  ),
                ),
              const SizedBox(height: 24),

              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: loadingName || starting ? null : startSession,

                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFE8B86D),
                    foregroundColor: const Color(0xFF30210C),

                    elevation: 0,

                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),

                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          starting ? 'Se pornește…' : 'Începe sesiunea',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward_rounded, size: 18),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
