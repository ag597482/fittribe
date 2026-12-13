import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/connected_state.dart';
import 'device_settings.dart';
import 'privacy_policy.dart';
import 'delete_account_dialog.dart';

import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';

import '../core/state.dart';
import '../core/ui.dart';

// Layouts translated from the four exported Stitch authentication screens.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.state});
  final HealthState state;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      phone = TextEditingController(),
      password = TextEditingController(),
      confirmation = TextEditingController(),
      temporary = TextEditingController();
  final Set<TextEditingController> visible = {};
  HealthState get s => widget.state;
  bool get signup => s.route == 'signup';
  bool get reset => s.route == 'temporary';
  bool get admin => s.route == 'admin-login';
  bool get unavailable =>
      s is ConnectedState &&
      ((s as ConnectedState).loading || (s as ConnectedState).busy);
  @override
  void dispose() {
    for (final c in [name, phone, password, confirmation, temporary]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget label(String title, {String? helper}) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            color: H.muted,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      if (helper != null)
        Text(helper, style: const TextStyle(fontSize: 10, color: H.muted)),
    ],
  );
  Widget passwordField(
    String title,
    TextEditingController c, {
    bool confirm = false,
    bool old = false,
    String? helper,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      label(title, helper: helper),
      const SizedBox(height: 7),
      TextFormField(
        controller: c,
        obscureText: !visible.contains(c),
        autocorrect: false,
        enableSuggestions: false,
        onChanged: (_) => setState(() {}),
        validator: (value) {
          if (value == null || value.isEmpty) {
            return 'Enter ${title.toLowerCase()}';
          }
          if (!old &&
              !s.isPreview &&
              (utf8.encode(value).length < 10 ||
                  utf8.encode(value).length > 128)) {
            return 'Use 10–128 UTF-8 bytes';
          }
          if (!old && s.isPreview && value.length < 8) {
            return 'Use at least 8 characters';
          }
          if (confirm && value != password.text) {
            return 'Passwords do not match';
          }
          if (reset && !confirm && !old && value == temporary.text) {
            return 'Choose a different password';
          }
          return null;
        },
        decoration: InputDecoration(
          hintText: signup
              ? (confirm ? 'Re-enter password' : 'Enter strong password')
              : '••••••••',
          fillColor: signup ? Colors.transparent : H.mint,
          prefixIcon: reset
              ? null
              : Icon(
                  confirm ? Icons.check_circle_outline : Icons.lock_outline,
                  size: 18,
                ),
          suffixIcon: IconButton(
            tooltip: visible.contains(c) ? 'Hide password' : 'Show password',
            onPressed: () => setState(() {
              visible.contains(c) ? visible.remove(c) : visible.add(c);
            }),
            icon: Icon(
              visible.contains(c)
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 19,
            ),
          ),
        ),
      ),
    ],
  );
  Widget phoneField() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      label('Mobile number', helper: signup ? null : 'India (+91)'),
      const SizedBox(height: 7),
      TextFormField(
        controller: phone,
        keyboardType: TextInputType.phone,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(10),
        ],
        validator: (v) => validPhone(v ?? '')
            ? null
            : 'Enter a valid 10-digit Indian mobile number',
        decoration: InputDecoration(
          hintText: 'Your 10-digit number',
          fillColor: signup ? Colors.transparent : H.mint,
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 12, right: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: H.mint,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 14,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Column(
                              children: [
                                Expanded(
                                  child: Container(
                                    color: const Color(0xFFFF9933),
                                  ),
                                ),
                                Expanded(child: Container(color: Colors.white)),
                                Expanded(
                                  child: Container(
                                    color: const Color(0xFF138808),
                                  ),
                                ),
                              ],
                            ),
                            Container(
                              width: 4,
                              height: 4,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFF000080),
                                  width: .7,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        '+91',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!signup)
                  const Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: SizedBox(
                      height: 18,
                      child: VerticalDivider(width: 1),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
  void submit() async {
    if (!form.currentState!.validate()) return;
    if (s is ConnectedState) {
      final connected = s as ConnectedState;
      if (reset) {
        await connected.changePassword(temporary.text, password.text);
      } else {
        await connected.authenticate(
          login: admin ? name.text : phone.text,
          password: password.text,
          name: signup ? name.text : null,
          asAdmin: admin,
        );
      }
      if (mounted && connected.error != null) toast(context, connected.error!);
      return;
    }
    if (reset) {
      s.completePasswordChange();
    } else {
      if (signup) s.displayName = name.text.trim();
      s.enterPreview(asAdmin: admin);
    }
  }

  void administratorLogin() async {
    if (!kIsWeb || s.isPreview) {
      s.go(admin ? 'login' : 'admin-login');
      return;
    }
    const configured = String.fromEnvironment('ADMIN_WEB_URL');
    final target = configured.isNotEmpty && !admin
        ? Uri.parse(configured)
        : Uri.base.replace(
            port: admin ? 18082 : 18083,
            path: '/',
            query: '',
            fragment: '',
          );
    final uri = target.replace(
      queryParameters: {'screen': admin ? 'login' : 'admin-login'},
    );
    await launchUrl(uri, webOnlyWindowName: '_self');
  }

  Widget brand({bool subtitle = true}) => Column(
    children: [
      Container(
        width: 64,
        height: 64,
        padding: const EdgeInsets.all(10),
        decoration: const BoxDecoration(color: H.mint, shape: BoxShape.circle),
        child: ClipOval(
          child: Image.asset('assets/stitch_images/1da936a252d19c6f.png'),
        ),
      ),
      const SizedBox(height: 16),
      GestureDetector(
        onLongPress: s is ConnectedState
            ? () => openDeviceSettings(context, s as ConnectedState)
            : null,
        child: Text('FitTribe', style: H.serif(subtitle ? 28 : 21)),
      ),
      if (subtitle) ...[
        const SizedBox(height: 6),
        const Text(
          '•  LONGEVITY & VITALITY  •',
          style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: H.muted),
        ),
      ],
    ],
  );
  Widget previewFooter({bool explore = true}) => Column(
    children: [
      TextButton(
        onPressed: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const PrivacyPolicyPage()),
        ),
        child: const Text('Privacy policy'),
      ),
      if (reset && s is ConnectedState)
        TextButton(
          onPressed: unavailable
              ? null
              : () => showDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) =>
                      DeleteAccountDialog(state: s as ConnectedState),
                ),
          child: const Text('Delete account instead'),
        ),

      const SizedBox(height: 20),
      if (s is ConnectedState) ...[
        if ((s as ConnectedState).busy || (s as ConnectedState).loading)
          const LinearProgressIndicator(),
        if ((s as ConnectedState).error != null)
          Note((s as ConnectedState).error!),
        if (explore)
          TextButton(
            onPressed: administratorLogin,
            child: Text(admin ? 'Back to user login' : 'Administrator login'),
          ),
      ] else if (explore)
        TextButton(
          onPressed: () => s.enterPreview(asAdmin: admin),
          child: const Text('Explore sample app'),
        ),
    ],
  );
  Widget loginBody() => Column(
    children: [
      brand(),
      const SizedBox(height: 28),
      Panel(
        padding: 28,
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: gap([
              const Heading(
                'Welcome back',
                subtitle: 'Log in to track your health journey',
              ),
              phoneField(),
              passwordField('Password', password, old: true),
              ActionButton(
                'Log in',
                icon: Icons.arrow_forward,
                trailingIcon: true,
                onPressed: unavailable ? null : submit,
              ),
              Center(
                child: TextButton(
                  onPressed: () => s.go('recovery'),
                  child: const Text(
                    'Forgot password? Contact administrator',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: H.muted),
                  ),
                ),
              ),
              const Row(
                children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14),
                    child: Text(
                      'OR',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 2,
                        color: H.muted,
                      ),
                    ),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
              Center(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Don’t have an account?',
                      style: TextStyle(fontSize: 12, color: H.muted),
                    ),
                    TextButton(
                      onPressed: () => s.go('signup'),
                      child: const Text(
                        'Create account ↗',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ], space: 20),
          ),
        ),
      ),
      previewFooter(),
    ],
  );
  Widget signupBody() => Column(
    children: [
      brand(subtitle: false),
      const SizedBox(height: 14),
      Text('Create account', style: H.serif(28)),
      const SizedBox(height: 8),
      const Text(
        'Begin your daily mindful health practice',
        textAlign: TextAlign.center,
        style: TextStyle(color: H.muted),
      ),
      const SizedBox(height: 14),
      const Badge('• Indian units · IST'),
      const SizedBox(height: 28),
      Panel(
        padding: 28,
        child: Form(
          key: form,
          child: Column(
            children: gap([
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label('Display name'),
                  const SizedBox(height: 7),
                  TextFormField(
                    controller: name,
                    decoration: const InputDecoration(
                      hintText: 'Your display name',
                      fillColor: Colors.transparent,
                      prefixIcon: Icon(Icons.person_outline, size: 18),
                    ),
                    validator: (v) => (v ?? '').trim().isEmpty
                        ? 'Enter your display name'
                        : null,
                  ),
                ],
              ),
              phoneField(),
              passwordField('Password', password),
              passwordField('Confirm password', confirmation, confirm: true),
              const Note(
                'Your health details stay private. You choose which aggregate progress to share with accepted peers.',
                icon: Icons.spa_outlined,
              ),
              ActionButton(
                'Create account',
                icon: Icons.arrow_forward,
                onPressed: unavailable ? null : submit,
              ),
            ], space: 23),
          ),
        ),
      ),
      const SizedBox(height: 14),
      TextButton(
        onPressed: () => s.go('login'),
        child: const Text('Already registered? Log in ›'),
      ),
      previewFooter(),
    ],
  );
  Widget recoveryBody() => Column(
    children: [
      const SizedBox(height: 12),
      SizedBox(
        height: 110,
        width: 140,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 106,
              height: 106,
              decoration: const BoxDecoration(
                color: H.sage,
                shape: BoxShape.circle,
              ),
            ),
            Container(
              width: 82,
              height: 82,
              decoration: const BoxDecoration(
                color: H.mint,
                shape: BoxShape.circle,
              ),
            ),
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.admin_panel_settings_outlined, size: 31),
            ),
            Positioned(
              right: 16,
              bottom: 2,
              child: Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  color: H.apricot,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.key_outlined,
                  size: 19,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      const Badge('ACCOUNT SUPPORT'),
      const SizedBox(height: 16),
      Text(
        'Password Recovery',
        style: H.serif(27),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 10),
      Text(
        'Contact your administrator to reset your password.',
        style: H.serif(18),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 18),
      const Text(
        'Your administrator will provide a temporary password so you can choose a new one and restore access.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: H.muted, height: 1.6),
      ),
      const SizedBox(height: 28),
      Panel(
        padding: 22,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: gap([
            Row(
              children: [
                const CircleAvatar(
                  radius: 17,
                  backgroundColor: H.mint,
                  child: Icon(Icons.local_hospital_outlined, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Support Desk / Admin',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        'Administrator contact',
                        style: TextStyle(fontSize: 11, color: H.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: H.mint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.support_agent_outlined, size: 22),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Support contact',
                          style: TextStyle(fontSize: 11, color: H.muted),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'contact.to.indra@gmail.com',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Note(
              'Email support for account access or deletion assistance. Never include your password in an email.',
              icon: Icons.info_outline,
            ),
          ], space: 18),
        ),
      ),
      const SizedBox(height: 18),
      ActionButton(
        'Copy contact details',
        secondary: true,
        icon: Icons.content_copy,
        onPressed: () async {
          await Clipboard.setData(
            const ClipboardData(text: 'contact.to.indra@gmail.com'),
          );
          if (mounted) toast(context, 'Support email copied.');
        },
      ),
      const SizedBox(height: 12),
      ActionButton(
        'Back to login',
        icon: Icons.login,
        onPressed: () => s.go('login'),
      ),
      previewFooter(explore: false),
    ],
  );
  Widget resetBody() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: gap([
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: H.sage,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          children: [
            Icon(Icons.lock_reset, size: 24),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'ACCOUNT SECURITY\nA new password is required',
                style: TextStyle(fontSize: 11, letterSpacing: .5),
              ),
            ),
            Badge('Required'),
          ],
        ),
      ),
      const Heading(
        'Choose a new password',
        subtitle: 'An administrator reset your password. Choose a new one to continue.',
      ),
      const Note(
        'Admin Notice\nAn administrator has reset your password. Please establish a new password for your account before continuing.',
        icon: Icons.verified_user_outlined,
      ),
      Panel(
        padding: 24,
        child: Form(
          key: form,
          child: Column(
            children: gap([
              passwordField(
                'Temporary password',
                temporary,
                old: true,
                helper: 'From administrator',
              ),
              passwordField(
                'New password',
                password,
                helper: 'Min. 10 characters',
              ),
              Row(
                children: [
                  for (var i = 0; i < 3; i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color: password.text.length >= (i + 1) * 4
                                ? H.green
                                : H.line,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              passwordField(
                'Confirm new password',
                confirmation,
                confirm: true,
              ),
              Row(
                children: [
                  Icon(
                    password.text.length >= 10
                        ? Icons.check_circle_outline
                        : Icons.radio_button_unchecked,
                    size: 16,
                    color: H.muted,
                  ),
                  const SizedBox(width: 9),
                  const Expanded(
                    child: Text(
                      'Minimum 10 characters',
                      style: TextStyle(fontSize: 12, color: H.muted),
                    ),
                  ),
                ],
              ),
            ], space: 22),
          ),
        ),
      ),
      ActionButton(
        'Update password',
        icon: Icons.security,
        onPressed: unavailable ? null : submit,
      ),
      if (s is ConnectedState)
        TextButton(
          onPressed: unavailable ? null : () => (s as ConnectedState).signOut(),
          child: const Text('Log out'),
        ),
      previewFooter(explore: false),
    ], space: 22),
  );
  Widget adminBody() => Column(
    children: [
      const CircleAvatar(
        radius: 34,
        backgroundColor: H.mint,
        child: Icon(Icons.admin_panel_settings_outlined, size: 34),
      ),
      const SizedBox(height: 22),
      const Text(
        'ADMIN WORKSPACE',
        style: TextStyle(fontSize: 10, letterSpacing: 2, color: H.muted),
      ),
      const SizedBox(height: 12),
      GestureDetector(
        onLongPress: s is ConnectedState
            ? () => openDeviceSettings(context, s as ConnectedState)
            : null,
        child: Text('FitTribe Admin', style: H.serif(32)),
      ),
      const SizedBox(height: 10),
      const Text(
        'Exercise & community management · IST',
        textAlign: TextAlign.center,
        style: TextStyle(color: H.muted, fontSize: 13),
      ),
      const SizedBox(height: 30),
      Panel(
        padding: 28,
        child: Form(
          key: form,
          child: Column(
            children: gap([
              Field(
                'Admin ID',
                controller: name,
                hint: 'Your admin ID',
                prefix: const Icon(Icons.badge_outlined, size: 18),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Enter your admin ID' : null,
              ),
              passwordField('Password', password, old: true),
              ActionButton(
                'Log in',
                icon: Icons.lock_open_outlined,
                onPressed: unavailable ? null : submit,
              ),
              const Note(
                'For authorized platform administrators.',
                icon: Icons.verified_user_outlined,
              ),
            ], space: 24),
          ),
        ),
      ),
      previewFooter(),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final recovery = s.route == 'recovery';
    return Scaffold(
      appBar: recovery || reset
          ? AppBar(
              backgroundColor: H.bg,
              scrolledUnderElevation: 0,
              leading: reset
                  ? const Icon(Icons.lock_outline, size: 20)
                  : IconButton(
                      tooltip: 'Back to login',
                      onPressed: () => s.go('login'),
                      icon: const Icon(Icons.arrow_back),
                    ),
              title: Text(
                recovery ? 'Contact administrator' : 'Password security',
                style: H.serif(19),
              ),
              centerTitle: true,
            )
          : admin
          ? AppBar(
              backgroundColor: H.bg,
              scrolledUnderElevation: 0,
              title: const Brand(compact: true),
            )
          : null,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              admin && c.maxWidth > 800 ? 72 : 24,
              20,
              32,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: admin ? 450 : 412),
                child: recovery
                    ? recoveryBody()
                    : reset
                    ? resetBody()
                    : signup
                    ? signupBody()
                    : admin
                    ? adminBody()
                    : loginBody(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
