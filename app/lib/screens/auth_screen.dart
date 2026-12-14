import 'package:flutter/material.dart';
import '../core/constants.dart';
import '../core/strings.dart';
import '../core/supa.dart';
import '../services/api.dart';
import '../widgets/common.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController(), _pass = TextEditingController();
  final _name = TextEditingController(), _phone = TextEditingController();
  bool signUp = false, busy = false, hide = true;
  String? city;

  @override
  void dispose() {
    _email.dispose(); _pass.dispose(); _name.dispose(); _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      if (signUp) {
        final c = cityByName(city)!;
        final res = await Api.signUp(
            email: _email.text.trim(), password: _pass.text, name: _name.text.trim(),
            phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
            city: c.name, province: c.province);
        if (!mounted) return;
        if (res.session == null) {
          showMsg(context, tr('check_email'));
          setState(() => signUp = false);
        } else {
          Navigator.pop(context);
        }
      } else {
        await Api.signIn(_email.text.trim(), _pass.text);
        if (mounted) Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _forgot() async {
    if (!_email.text.contains('@')) {
      showMsg(context, tr('email'), error: true);
      return;
    }
    try {
      await Api.resetPassword(_email.text.trim());
      if (mounted) showMsg(context, tr('reset_sent'));
    } catch (e) {
      if (mounted) showMsg(context, errText(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(signUp ? tr('sign_up') : tr('sign_in'))),
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(20), children: [
            Center(child: Text(tr('app_name'),
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800))),
            Center(child: Text(tr('tagline'))),
            const SizedBox(height: 20),
            Form(
              key: _form,
              child: Column(children: [
                if (signUp) ...[
                  TextFormField(controller: _name, decoration: InputDecoration(labelText: tr('full_name')),
                      validator: (v) => (v ?? '').trim().length < 2 ? tr('full_name') : null),
                  const SizedBox(height: 12),
                  CityDropdown(value: city, onChanged: (v) => setState(() => city = v)),
                  const SizedBox(height: 12),
                  TextFormField(controller: _phone, keyboardType: TextInputType.phone,
                      decoration: InputDecoration(labelText: tr('phone')),
                      validator: (v) => (v ?? '').trim().isEmpty || phoneRegex.hasMatch(v!.trim())
                          ? null : 'e.g. 03001234567'),
                  const SizedBox(height: 12),
                ],
                TextFormField(controller: _email, keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(labelText: tr('email')),
                    validator: (v) => (v ?? '').contains('@') ? null : tr('email')),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _pass, obscureText: hide,
                  decoration: InputDecoration(labelText: tr('password'),
                      suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility : Icons.visibility_off),
                          onPressed: () => setState(() => hide = !hide))),
                  validator: (v) => (v ?? '').length < 8 ? tr('password') : null,
                ),
              ]),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: busy ? null : () {
                if (signUp && city == null) { showMsg(context, tr('city'), error: true); return; }
                _submit();
              },
              child: busy
                  ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(signUp ? tr('sign_up') : tr('sign_in')),
            ),
            if (!signUp) TextButton(onPressed: _forgot, child: Text(tr('forgot_password'))),
            TextButton(
              onPressed: () => setState(() => signUp = !signUp),
              child: Text(signUp ? tr('sign_in') : tr('sign_up')),
            ),
          ]),
        ),
      );
}
