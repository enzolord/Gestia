import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/settings/presentation/settings_providers.dart';
import 'package:gestia/features/staff/presentation/staff_lock_screen.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';
import 'package:gestia/features/staff/presentation/staff_session.dart';
import 'package:material_ui/material_ui.dart';

/// Protège l'application par code PIN : tant que personne n'est connecté,
/// l'écran de verrouillage recouvre l'application (dont l'état est
/// conservé). Verrouille après l'inactivité réglée dans les Paramètres, et
/// déconnecte un compte désactivé ou dont le PIN a été retiré.
class StaffGate extends ConsumerStatefulWidget {
  const StaffGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<StaffGate> createState() => _StaffGateState();
}

class _StaffGateState extends ConsumerState<StaffGate> {
  Timer? _idle;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _idle?.cancel();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    _resetIdle();
    return false;
  }

  void _resetIdle() {
    _idle?.cancel();
    final minutes = ref.read(autoLockMinutesProvider).value ?? 0;
    if (minutes <= 0 || ref.read(currentStaffProvider) == null) return;
    _idle = Timer(Duration(minutes: minutes), () {
      if (mounted) ref.read(currentStaffProvider.notifier).signOut();
    });
  }

  @override
  Widget build(BuildContext context) {
    final staff = ref.watch(currentStaffProvider);
    ref
      ..listen(currentStaffProvider, (_, _) => _resetIdle())
      ..listen(autoLockMinutesProvider, (_, _) => _resetIdle())
      // Compte modifié ailleurs (autre appareil, écran Personnel).
      ..listen(allStaffProvider, (_, next) {
        final current = ref.read(currentStaffProvider);
        final rows = next.value;
        if (current == null || rows == null) return;
        final row = rows.where((s) => s.id == current.id).firstOrNull;
        final notifier = ref.read(currentStaffProvider.notifier);
        if (row == null || !row.isActive || row.deletedAt != null) {
          notifier.signOut();
        } else if (row != current) {
          notifier.refresh(row);
        }
      });
    final locked = staff == null;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _resetIdle(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: locked,
            child: TickerMode(enabled: !locked, child: widget.child),
          ),
          if (locked)
            // Navigateur propre : dialogues et champs de saisie de l'écran
            // de verrouillage.
            Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => const StaffLockScreen(),
              ),
            ),
        ],
      ),
    );
  }
}
