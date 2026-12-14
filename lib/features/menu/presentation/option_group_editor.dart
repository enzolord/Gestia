import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/menu/presentation/menu_actions.dart';
import 'package:material_ui/material_ui.dart';

/// Ouvre le formulaire d'un groupe d'options ([group] nul : nouveau).
Future<void> showOptionGroupEditor(
  BuildContext context, {
  MenuOptionGroup? group,
}) => showDialog<void>(
  context: context,
  builder: (_) => OptionGroupEditor(group: group),
);

class _OptionRow {
  _OptionRow({
    this.id,
    String name = '',
    String price = '',
    this.available = true,
  }) : name = TextEditingController(text: name),
       price = TextEditingController(text: price);

  final String? id;
  final TextEditingController name;
  final TextEditingController price;
  bool available;

  void dispose() {
    name.dispose();
    price.dispose();
  }
}

/// Groupe d'options : nom, nombre de choix permis, choix et suppléments.
class OptionGroupEditor extends ConsumerStatefulWidget {
  const OptionGroupEditor({this.group, super.key});

  final MenuOptionGroup? group;

  @override
  ConsumerState<OptionGroupEditor> createState() => _OptionGroupEditorState();
}

class _OptionGroupEditorState extends ConsumerState<OptionGroupEditor> {
  late final _name = TextEditingController(text: widget.group?.name ?? '');
  late int _min = widget.group?.minSelect ?? 0;
  late int _max = widget.group?.maxSelect ?? 1;
  late final List<_OptionRow> _options = [
    for (final o in widget.group?.options ?? const <MenuOption>[])
      _OptionRow(
        id: o.id,
        name: o.name,
        price: o.priceDeltaXaf == 0 ? '' : '${o.priceDeltaXaf}',
        available: o.isAvailable,
      ),
    if (widget.group == null) _OptionRow(),
  ];
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    for (final o in _options) {
      o.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final options = <OptionDraft>[];
    for (final o in _options) {
      final price = o.price.text.trim().isEmpty
          ? 0
          : parsePriceInput(o.price.text);
      if (price == null) {
        setState(
          () => _error = 'Supplément illisible pour « ${o.name.text.trim()} ».',
        );
        return;
      }
      options.add(
        OptionDraft(
          id: o.id,
          name: o.name.text,
          priceDeltaXaf: price,
          isAvailable: o.available,
        ),
      );
    }
    final draft = OptionGroupDraft(
      id: widget.group?.id,
      name: _name.text,
      minSelect: _min,
      maxSelect: _max,
      options: options,
    );
    try {
      draft.validated();
    } on MenuException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    final id = await runMenuAction(
      context,
      ref,
      (r, staff) => r.saveOptionGroup(draft, staffId: staff),
    );
    if (id != null && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.group == null
            ? 'Nouveau groupe d’options'
            : 'Modifier le groupe',
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    key: const Key('group-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              TextField(
                key: const Key('group-name'),
                controller: _name,
                maxLength: MenuLimits.groupNameLength,
                decoration: const InputDecoration(
                  labelText: 'Nom du groupe',
                  hintText: 'Accompagnement, Supplément, Cuisson…',
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      key: const Key('group-min'),
                      initialValue: _min,
                      decoration: const InputDecoration(labelText: 'Minimum'),
                      items: [
                        for (var n = 0; n <= MenuLimits.maxSelect; n++)
                          DropdownMenuItem(
                            value: n,
                            child: Text(n == 0 ? '0 (facultatif)' : '$n'),
                          ),
                      ],
                      onChanged: (v) => setState(() {
                        _min = v ?? 0;
                        if (_max < _min) _max = _min;
                      }),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      key: ValueKey('group-max-$_max'),
                      initialValue: _max,
                      decoration: const InputDecoration(labelText: 'Maximum'),
                      items: [
                        for (var n = 1; n <= MenuLimits.maxSelect; n++)
                          DropdownMenuItem(value: n, child: Text('$n')),
                      ],
                      onChanged: (v) => setState(() => _max = v ?? 1),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Choix',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final (index, o) in _options.indexed)
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        key: Key('option-name-$index'),
                        controller: o.name,
                        decoration: const InputDecoration(labelText: 'Choix'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        key: Key('option-price-$index'),
                        controller: o.price,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Supplément',
                          suffixText: 'FCFA',
                        ),
                      ),
                    ),
                    Tooltip(
                      message: o.available ? 'En vente' : 'En rupture',
                      child: Switch(
                        value: o.available,
                        onChanged: (v) => setState(() => o.available = v),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Retirer le choix',
                      icon: const Icon(Icons.close),
                      onPressed: () =>
                          setState(() => _options.removeAt(index).dispose()),
                    ),
                  ],
                ),
              TextButton.icon(
                key: const Key('option-add'),
                onPressed: () => setState(() => _options.add(_OptionRow())),
                icon: const Icon(Icons.add),
                label: const Text('Ajouter un choix'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const Key('group-save'),
          onPressed: _save,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
