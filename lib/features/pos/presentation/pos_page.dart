import 'package:gestia/features/pos/presentation/widgets/menu_panel.dart';
import 'package:gestia/features/pos/presentation/widgets/ticket_panel.dart';
import 'package:material_ui/material_ui.dart';

/// Caisse : la carte à gauche, le ticket à droite (empilés sur téléphone).
class PosPage extends StatelessWidget {
  const PosPage({super.key});

  static const _wideBreakpoint = 900.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= _wideBreakpoint) {
          return const Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: MenuPanel()),
              VerticalDivider(width: 1),
              SizedBox(width: 400, child: TicketPanel()),
            ],
          );
        }
        return const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 3, child: MenuPanel()),
            Divider(height: 1),
            Expanded(flex: 4, child: TicketPanel()),
          ],
        );
      },
    );
  }
}
