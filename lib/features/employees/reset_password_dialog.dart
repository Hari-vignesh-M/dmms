import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/network/api_client.dart';
import '../../core/widgets/basics.dart';

/// A readable temporary password (no look-alike characters such as 0/O or 1/l/I).
String generateTempPassword([int length = 12]) {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
  final rnd = Random.secure();
  return List.generate(length, (_) => chars[rnd.nextInt(chars.length)]).join();
}

const minTempPasswordLength = 8;

String? tempPasswordError(String? v, {bool optional = false}) {
  if (v == null || v.isEmpty) return optional ? null : 'Enter a password';
  return v.length < minTempPasswordLength ? 'Use at least $minTempPasswordLength characters' : null;
}

/// Lets an admin set a new temporary password for [employee] (no email involved).
/// The employee is made to choose their own password the next time they sign in.
Future<void> showResetPasswordDialog(BuildContext context, ApiClient api, Map<String, dynamic> employee) async {
  final password = TextEditingController(text: generateTempPassword());
  final formKey = GlobalKey<FormState>();
  var busy = false;
  String? error;

  final done = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dc) => StatefulBuilder(builder: (dc, setS) {
      return AlertDialog(
        title: const Text('Reset password'),
        content: SizedBox(
          width: 440,
          child: Form(
            key: formKey,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Set a temporary password for ${employee['full_name']}. Tell them this password; they will be asked to choose their own when they sign in.'),
              const SizedBox(height: 16),
              TextFormField(
                controller: password,
                decoration: InputDecoration(
                  labelText: 'Temporary password',
                  suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: 'Generate', icon: const Icon(Icons.autorenew), onPressed: () => setS(() => password.text = generateTempPassword())),
                    IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy_outlined), onPressed: () => Clipboard.setData(ClipboardData(text: password.text))),
                  ]),
                ),
                validator: tempPasswordError,
              ),
              if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error))),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(dc, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (!formKey.currentState!.validate()) return;
                    setS(() {
                      busy = true;
                      error = null;
                    });
                    try {
                      await api.post('/employees/${employee['id']}/reset-password', {'password': password.text});
                      if (dc.mounted) Navigator.pop(dc, true);
                    } catch (e) {
                      setS(() {
                        busy = false;
                        error = errorText(e);
                      });
                    }
                  },
            child: Text(busy ? 'Saving…' : 'Set password'),
          ),
        ],
      );
    }),
  );
  password.dispose();
  if (done == true && context.mounted) showMessage(context, 'Password set for ${employee['full_name']}. They must change it at next sign-in.');
}
