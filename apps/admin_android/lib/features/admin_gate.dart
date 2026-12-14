import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';
import 'dashboard_screen.dart';
import 'login_screen.dart';

class AdminGate extends StatefulWidget {
  const AdminGate({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<AdminGate> {
  bool _loading = true;
  bool _authorized = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      await widget.auth.initialize();
      if (widget.auth.hasSession) {
        await widget.auth.verifyAdmin();
        _authorized = true;
      }
    } catch (_) {
      try { await widget.auth.signOut(); } catch (_) { /* platform storage may be unavailable in widget tests */ }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _signedIn() async {
    if (!mounted) return;
    setState(() {
      _authorized = true;
      _loading = false;
    });
  }

  Future<void> _signedOut() async {
    await widget.auth.signOut();
    if (mounted) setState(() => _authorized = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_authorized) {
      return LoginScreen(auth: widget.auth, onSignedIn: _signedIn);
    }
    return DashboardScreen(auth: widget.auth, onSignOut: _signedOut);
  }
}
