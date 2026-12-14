import 'package:flutter/material.dart';
import '../../core/auth/supabase_auth_service.dart';
import '../home/home_screen.dart';
import 'login_screen.dart';
import 'onboarding_screen.dart';
import 'welcome_screen.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.authService});
  final SupabaseAuthService authService;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _loading = true;
  bool _authenticated = false;
  bool _profileCompleted = false;
  bool _showLogin = false;
  bool _connectionProblem = false;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      await widget.authService.initialize();
      final session = await widget.authService.getSession();
      final user = session?['user'];
      if (!mounted) return;
      setState(() {
        _authenticated = user != null;
        _profileCompleted = user is Map && user['profile_completed'] == true;
        _connectionProblem = false;
        _loading = false;
      });
    } catch (_) {
      // A transport/server failure is not proof that the customer's session
      // is invalid. Keep the locally stored token and offer an explicit retry.
      if (!mounted) return;
      setState(() {
        _connectionProblem = true;
        _loading = false;
      });
    }
  }

  Future<void> _refreshSession() async {
    setState(() {
      _loading = true;
      _connectionProblem = false;
    });
    await _restoreSession();
  }

  Future<void> _signOut() async {
    await widget.authService.signOut();
    if (mounted) {
      setState(() {
        _authenticated = false;
        _profileCompleted = false;
        _showLogin = false;
        _connectionProblem = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_connectionProblem) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off_rounded, size: 58),
                    const SizedBox(height: 18),
                    Text(
                      'تعذر الاتصال بخدمة HALAWIN',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'لم يتم تسجيل خروجك. احتفظنا بجلسة الدخول على الجهاز، '
                      'لكن لا يمكن التحقق منها حالياً. افحص اتصال الإنترنت ثم أعد المحاولة.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 22),
                    FilledButton.icon(
                      onPressed: _refreshSession,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('إعادة الاتصال'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (!_authenticated && !_showLogin) {
      return WelcomeScreen(
        onContinue: () => setState(() => _showLogin = true),
      );
    }
    if (!_authenticated) {
      return LoginScreen(
        authService: widget.authService,
        onAuthenticated: _refreshSession,
      );
    }
    if (!_profileCompleted) {
      return OnboardingScreen(
        authService: widget.authService,
        onCompleted: _refreshSession,
      );
    }
    return HomeScreen(
      authService: widget.authService,
      onSignOut: _signOut,
    );
  }
}
