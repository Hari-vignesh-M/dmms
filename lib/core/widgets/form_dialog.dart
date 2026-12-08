import 'package:flutter/material.dart';
import '../network/api_exception.dart';

/// Standard create/edit dialog: validates the form, runs [onSave], shows API errors inline.
/// Returns true when saved. [fields] rebuilds on setState so dependent dropdowns work.
Future<bool> showFormDialog(
  BuildContext context, {
  required String title,
  required List<Widget> Function(StateSetter setState) fields,
  required Future<void> Function() onSave,
  String saveLabel = 'Save',
  double width = 460,
  bool destructive = false,
}) async {
  final key = GlobalKey<FormState>();
  final navigator = Navigator.of(context);
  final route = DialogRoute<bool>(
    context: context,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    builder: (dc) {
      String? error;
      bool busy = false;
      return StatefulBuilder(
        builder: (dc, setS) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: width,
            child: Form(
              key: key,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final f in fields(setS)) Padding(padding: const EdgeInsets.only(bottom: 14), child: f),
                  if (error != null) Text(error!, style: TextStyle(color: Theme.of(dc).colorScheme.error)),
                ]),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: busy ? null : () => Navigator.pop(dc, false), child: const Text('Cancel')),
            FilledButton(
              style: destructive ? FilledButton.styleFrom(backgroundColor: Theme.of(dc).colorScheme.error) : null,
              onPressed: busy
                  ? null
                  : () async {
                      if (!key.currentState!.validate()) return;
                      setS(() { busy = true; error = null; });
                      try {
                        await onSave();
                        if (dc.mounted) Navigator.pop(dc, true);
                      } catch (e) {
                        setS(() { busy = false; error = e is ApiException ? e.message : 'Something went wrong. Please try again.'; });
                      }
                    },
              child: Text(busy ? 'Saving…' : saveLabel),
            ),
          ],
        ),
      );
    },
  );
  final ok = await navigator.push<bool>(route);
  // The push future completes as soon as the dialog starts closing, while its exit animation still rebuilds the
  // fields. Callers dispose their TextEditingControllers right after this returns, so wait until it is fully gone.
  await route.completed;
  return ok ?? false;
}

String? requiredText(String? v, {int min = 1}) => (v == null || v.trim().length < min) ? (min > 1 ? 'At least $min characters' : 'Required') : null;

String? positiveNumber(String? v) {
  final n = num.tryParse((v ?? '').trim());
  return (n == null || n <= 0) ? 'Enter an amount above 0' : null;
}

String? optionalNumber(String? v) => (v == null || v.trim().isEmpty || num.tryParse(v.trim()) != null) ? null : 'Enter a number';
