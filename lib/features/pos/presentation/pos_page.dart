import 'package:gestia/core/ui/module_placeholder.dart';
import 'package:material_ui/material_ui.dart';

class PosPage extends StatelessWidget {
  const PosPage({super.key});

  @override
  Widget build(BuildContext context) => const ModulePlaceholder(
    icon: Icons.point_of_sale,
    title: 'Caisse',
    description:
        'Prise de commande, encaissement espèces et Mobile Money, tickets.',
  );
}
