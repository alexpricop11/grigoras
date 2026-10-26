import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:screen_retriever/screen_retriever.dart';

import '../services/user_preferences_services.dart';
import '../widgets/grigoras_mascot.dart';
import '../widgets/companion.dart';
import '../services/desktop_window_service.dart';

class StartScreen extends StatefulWidget {
  const StartScreen({super.key});

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  final UserPreferencesServices _userPreferencesService =
      UserPreferencesServices();
  String? username;
  final TextEditingController nameController = TextEditingController();
  bool sessionStarted = false;

  @override
  void initState() {
    super.initState();
    loadUserName();
  }

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  Future<void> loadUserName() async {
    final savedName = await _userPreferencesService.getUserName();
    if (!mounted) return;
    setState(() {
      username = savedName;
      if (savedName != null) {
        nameController.text = savedName;
      }
    });
  }

  Future<String?> saveUserName() async {
    final name = await _userPreferencesService.saveUserName(
      nameController.text,
    );

    if (name == null || !mounted) {
      return null;
    }

    setState(() {
      username = name;
    });
    return name;
  }

  Future<void> startSession() async {
    final name = await saveUserName();

    if (name == null) {
      return;
    }

    const mascotSize = Size(280, 320);

    final display = await screenRetriever.getPrimaryDisplay();

    final visiblePosition = display.visiblePosition ?? Offset.zero;

    final visibleSize = display.visibleSize ?? display.size;

    final position = Offset(
      visiblePosition.dx + visibleSize.width - mascotSize.width - 20,
      visiblePosition.dy + visibleSize.height - mascotSize.height - 20,
    );

    await windowManager.setAsFrameless();
    await windowManager.setResizable(false);
    await windowManager.setAlwaysOnTop(true);
    await windowManager.setSkipTaskbar(true);
    await windowManager.setBackgroundColor(Colors.transparent);

    final bounds = DesktopWindowService.fit(
      position & mascotSize,
      visiblePosition & visibleSize,
    );
    await windowManager.setSize(bounds.size);
    await windowManager.setPosition(bounds.topLeft);

    if (!mounted) return;
    setState(() {
      sessionStarted = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (sessionStarted) {
      return buildMascot();
    }

    return Scaffold(
      backgroundColor: const Color(0xFF111318),
      body: buildFirstStart(),
    );
  }

  Widget buildMascot() {
    return Companion(username: username ?? 'prietene');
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
                  'Sunt aici să lucrăm împreună și să te ajut când ai nevoie.',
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
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Numele tău',
                  hintStyle: const TextStyle(color: Color(0xFF6B7280)),

                  filled: true,
                  fillColor: const Color(0xFF1A1D24),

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
                    borderSide: const BorderSide(color: Color(0xFF2A2E37)),
                  ),

                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: Color(0xFF6366F1),
                      width: 1.5,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 24),

              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: startSession,

                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6366F1),
                    foregroundColor: Colors.white,

                    elevation: 0,

                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),

                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Începe sesiunea',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),

                      SizedBox(width: 8),

                      Icon(Icons.arrow_forward_rounded, size: 18),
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

  Widget buildWelcomeBack() {
    return Text(
      'Salut $username',
      style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
    );
  }
}
