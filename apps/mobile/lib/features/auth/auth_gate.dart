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

  @override
  void initState() { super.initState(); _restoreSession(); }

  Future<void> _restoreSession() async {
    try {
      await widget.authService.initialize();
      final session = await widget.authService.getSession();
      final user = session?['user'];
      if (mounted) setState(() {
        _authenticated = user != null;
        _profileCompleted = user is Map && user['profile_completed'] == true;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() { _authenticated=false; _profileCompleted=false; _loading=false; });
    }
  }

  Future<void> _refreshSession() async {
    setState(()=>_loading=true);
    await _restoreSession();
  }

  Future<void> _signOut() async {
    await widget.authService.signOut();
    if (mounted) { setState(() { _authenticated = false; _profileCompleted = false; _showLogin = false; }); }
  }

  @override
  Widget build(BuildContext context) {
    if(_loading) return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if(!_authenticated && !_showLogin) return WelcomeScreen(onContinue:()=>setState(()=>_showLogin=true));
    if(!_authenticated) return LoginScreen(authService:widget.authService,onAuthenticated:_refreshSession);
    if(!_profileCompleted) return OnboardingScreen(authService:widget.authService,onCompleted:_refreshSession);
    return HomeScreen(authService:widget.authService,onSignOut:_signOut);
  }
}
