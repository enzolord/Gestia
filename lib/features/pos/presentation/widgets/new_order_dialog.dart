import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';
import 'package:gestia/features/pos/presentation/pos_actions.dart';
import 'package:material_ui/material_ui.dart';

typedef NewOrderChoice = ({OrderType type, String? tableId});

/// Ouverture d'un ticket : type de commande et, sur place, la table.
class NewOrderDialog extends StatefulWidget {
  const NewOrderDialog({required this.tables, super.key});

  final List<PosTable> tables;

  @override
  State<NewOrderDialog> createState() => _NewOrderDialogState();
}

class _NewOrderDialogState extends State<NewOrderDialog> {
  OrderType _type = OrderType.dineIn;
  String? _tableId;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nouveau ticket'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<OrderType>(
            segments: [
              for (final t in OrderType.values)
                ButtonSegment(value: t, label: Text(orderTypeLabel(t))),
            ],
            selected: {_type},
            onSelectionChanged: (s) => setState(() {
              _type = s.single;
              if (_type != OrderType.dineIn) _tableId = null;
            }),
          ),
          if (_type == OrderType.dineIn && widget.tables.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in widget.tables)
                  ChoiceChip(
                    label: Text(t.label),
                    selected: _tableId == t.id,
                    onSelected: (on) =>
                        setState(() => _tableId = on ? t.id : null),
                  ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Retour'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context)
                  .pop<NewOrderChoice>((type: _type, tableId: _tableId)),
          child: const Text('Ouvrir le ticket'),
        ),
      ],
    );
  }
}
