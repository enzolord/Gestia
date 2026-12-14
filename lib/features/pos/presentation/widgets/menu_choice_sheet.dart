import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:material_ui/material_ui.dart';

/// Choix de la variante et des options d'un article à la caisse. Renvoie
/// `null` si le serveur annule.
Future<MenuSelection?> showMenuChoiceSheet(
  BuildContext context,
  MenuEntry item,
) => showModalBottomSheet<MenuSelection>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => MenuChoiceSheet(item: item),
);

class MenuChoiceSheet extends StatefulWidget {
  const MenuChoiceSheet({required this.item, super.key});

  final MenuEntry item;

  @override
  State<MenuChoiceSheet> createState() => _MenuChoiceSheetState();
}

class _MenuChoiceSheetState extends State<MenuChoiceSheet> {
  late String? _variantId = widget.item.variants.length == 1
      ? widget.item.variants.single.id
      : null;
  final _options = <String>{};

  MenuEntry get _item => widget.item;

  /// Libellé et prix, ou l'erreur qui empêche encore de valider.
  (PricedSelection?, String?) _evaluate() {
    try {
      return (
        MenuSelectionPricer.price(
          name: _item.name,
          basePriceXaf: _item.priceXaf,
          variants: _item.variants,
          groups: _item.optionGroups,
          selection: _selection,
        ),
        null,
      );
    } on MenuException catch (e) {
      return (null, e.message);
    }
  }

  MenuSelection get _selection =>
      MenuSelection(variantId: _variantId, optionIds: [..._options]);

  void _toggle(MenuOptionGroup group, MenuOption option, bool on) {
    setState(() {
      if (!on) {
        _options.remove(option.id);
        return;
      }
      if (group.maxSelect == 1) {
        _options.removeAll(group.options.map((o) => o.id));
      } else if (group.options.where((o) => _options.contains(o.id)).length >=
          group.maxSelect) {
        return;
      }
      _options.add(option.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final (priced, error) = _evaluate();
    final description = _item.description;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_item.name, style: Theme.of(context).textTheme.titleLarge),
              if (description != null) Text(description),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (_item.variants.isNotEmpty) ...[
                      const _GroupTitle('Variante', '1 choix obligatoire'),
                      RadioGroup<String>(
                        groupValue: _variantId,
                        onChanged: (id) => setState(() => _variantId = id),
                        child: Column(
                          children: [
                            for (final v in _item.variants)
                              RadioListTile<String>(
                                key: Key('choice-variant-${v.id}'),
                                value: v.id,
                                title: Text(v.name),
                                secondary: Text(formatXaf(v.priceXaf)),
                              ),
                          ],
                        ),
                      ),
                    ],
                    for (final g in _item.optionGroups) ...[
                      _GroupTitle(g.name, g.ruleLabel),
                      for (final o in g.options)
                        CheckboxListTile(
                          key: Key('choice-option-${o.id}'),
                          value: _options.contains(o.id),
                          onChanged: (on) => _toggle(g, o, on ?? false),
                          title: Text(o.name),
                          secondary: o.priceDeltaXaf > 0
                              ? Text('+ ${formatXaf(o.priceDeltaXaf)}')
                              : null,
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('choice-confirm'),
                onPressed: priced == null
                    ? null
                    : () => Navigator.of(context).pop(_selection),
                child: Text(
                  priced == null
                      ? error ?? 'Faites vos choix'
                      : 'Ajouter · ${formatXaf(priced.unitPriceXaf)}',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.title, this.rule);

  final String title;
  final String rule;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: title,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: '  $rule'),
        ],
      ),
    ),
  );
}
