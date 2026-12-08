import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/auth/auth_provider.dart';
import '../../core/network/api_client.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/basics.dart';

/// Employees may edit only the personal details the API allows (phone, address, emergency contact).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController _phone, _address, _ecName, _ecPhone;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = context.read<AuthProvider>().employee ?? {};
    _phone = TextEditingController(text: e['phone'] as String? ?? '');
    _address = TextEditingController(text: e['address'] as String? ?? '');
    _ecName = TextEditingController(text: e['emergency_contact_name'] as String? ?? '');
    _ecPhone = TextEditingController(text: e['emergency_contact_phone'] as String? ?? '');
  }

  @override
  void dispose() {
    for (final c in [_phone, _address, _ecName, _ecPhone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await context.read<ApiClient>().patch('/auth/me', {
        'phone': _phone.text.trim(),
        'address': _address.text.trim(),
        'emergency_contact_name': _ecName.text.trim(),
        'emergency_contact_phone': _ecPhone.text.trim(),
      });
      if (!mounted) return;
      await context.read<AuthProvider>().loadProfile();
      if (mounted) showMessage(context, 'Profile updated');
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), error: true);
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final e = auth.employee ?? {};
    return ListView(padding: const EdgeInsets.all(24), children: [
      const PageHeader(title: 'My profile', subtitle: 'Your details. Fields managed by HR are read-only.'),
      Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 40, runSpacing: 14, children: [
                _info('Name', auth.name),
                _info('Employee ID', e['employee_code'] as String? ?? '—'),
                _info('Email', auth.email),
                _info('Role', auth.roleName),
                _info('Department', (e['department'] as Map?)?['name'] as String? ?? '—'),
                _info('Designation', (e['designation'] as Map?)?['name'] as String? ?? '—'),
                _info('Joined', dateText(e['date_of_joining'])),
              ]),
              const Divider(height: 36),
              TextField(controller: _phone, decoration: const InputDecoration(labelText: 'Phone')),
              const SizedBox(height: 14),
              TextField(controller: _address, maxLines: 2, decoration: const InputDecoration(labelText: 'Address')),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: TextField(controller: _ecName, decoration: const InputDecoration(labelText: 'Emergency contact name'))),
                const SizedBox(width: 12),
                Expanded(child: TextField(controller: _ecPhone, decoration: const InputDecoration(labelText: 'Emergency contact phone'))),
              ]),
              const SizedBox(height: 20),
              FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save changes')),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _info(String label, String value) => SizedBox(
        width: 200,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(value.isEmpty ? '—' : value, style: Theme.of(context).textTheme.titleSmall),
        ]),
      );
}
