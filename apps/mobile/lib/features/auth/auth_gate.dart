import 'package:flutter/material.dart';

import '../../core/auth/neon_auth_service.dart';
import '../home/home_screen.dart';
import 'login_screen.dart';
import 'welcome_screen.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.authService});

  final NeonAuthService authService;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _loading = true;
  bool _authenticated = false;
  bool _showLogin = false;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      await widget.authService.initialize();
      final session = await widget.authService.getSession();
      if (mounted) {
        setState(() {
          _authenticated = session != null && session['user'] != null;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _authenticated = false;
          _loading = false;
        });
      }
    }
  }

  void _onAuthenticated() {
    if (mounted) setState(() => _authenticated = true);
  }

  Future<void> _signOut() async {
    await widget.authService.signOut();
    if (mounted) setState(() => _authenticated = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: Color(0xFF81245F)),
        ),
      );
    }

    if (!_authenticated) {
      return LoginScreen(
        authService: widget.authService,
        onAuthenticated: _onAuthenticated,
      );
    }

    return HomeScreen(authService: widget.authService, onSignOut: _signOut);
  }
}
