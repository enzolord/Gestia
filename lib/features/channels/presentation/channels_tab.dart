import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/features/channels/domain/channel_sync.dart';
import 'package:gestia/features/channels/presentation/channel_providers.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/presentation/hotel_actions.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Canaux de vente : chaque chambre reliée à Booking.com, Expedia… par un
/// calendrier iCal importé (leurs réservations) et exporté (nos nuits prises).
class ChannelsTab extends ConsumerWidget {
  const ChannelsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(channelSyncRunnerProvider);
    final feeds = ref.watch(channelFeedsProvider).value ?? const [];
    final rooms = ref.watch(roomsProvider).value ?? const <Room>[];
    return Scaffold(
      floatingActionButton: rooms.isEmpty
          ? null
          : FloatingActionButton.extended(
              heroTag: null,
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const ChannelFeedDialog(),
              ),
              icon: const Icon(Icons.add_link),
              label: const Text('Relier une chambre'),
            ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Calendriers iCal : collez dans Gestia le lien d’export '
                      'du canal, et donnez au canal le calendrier de Gestia.',
                    ),
                  ),
                  if (feeds.isNotEmpty)
                    TextButton.icon(
                      key: const Key('channels-sync-all'),
                      onPressed: () => _sync(context, ref),
                      icon: const Icon(Icons.sync),
                      label: const Text('Synchroniser'),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (feeds.isEmpty)
                const EmptyState(
                  icon: Icons.travel_explore,
                  title: 'Aucun canal relié',
                  message:
                      'Reliez une chambre à Booking.com ou Expedia pour '
                      'importer leurs réservations et éviter les doublons.',
                ),
              for (final f in feeds) _FeedCard(feed: f),
            ],
          ),
        ),
      ),
    );
  }

  static Future<void> _sync(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final service = await ref.read(channelSyncServiceProvider.future);
    final results = await service.syncDue(force: true);
    final created = results.values.fold(0, (s, o) => s + o.created);
    final cancelled = results.values.fold(0, (s, o) => s + o.cancelled);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Synchronisation terminée : $created nouvelle(s), '
          '$cancelled annulée(s).',
        ),
      ),
    );
  }
}

class _FeedCard extends ConsumerWidget {
  const _FeedCard({required this.feed});

  final ChannelFeed feed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = GestiaPalette.of(context);
    final f = feed;
    final status = switch (f) {
      ChannelFeed(importUrl: null) => 'Export seulement',
      ChannelFeed(:final lastError?) => lastError,
      ChannelFeed(:final lastSyncAt?) =>
        'Synchronisé le ${formatDay(lastSyncAt.toLocal())} à '
            '${_time(lastSyncAt.toLocal())}',
      _ => 'En attente de la première synchronisation',
    };
    final url = ref.watch(calendarPublisherProvider).urlFor(f.exportToken);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.bed),
        title: Text('Chambre ${f.roomNumber} · ${f.channel.label}'),
        subtitle: Text(
          status,
          style: TextStyle(color: f.lastError == null ? p.muted : p.dangerFg),
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (action) => switch (action) {
            'export' => _copyExport(context, ref, url),
            'edit' => showDialog<void>(
              context: context,
              builder: (_) => ChannelFeedDialog(feed: f),
            ),
            _ => _remove(context, ref),
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'export',
              child: Text(
                url == null
                    ? 'Copier le calendrier Gestia (.ics)'
                    : 'Copier le lien du calendrier Gestia',
              ),
            ),
            const PopupMenuItem(value: 'edit', child: Text('Modifier')),
            const PopupMenuItem(value: 'remove', child: Text('Retirer')),
          ],
        ),
      ),
    );
  }

  Future<void> _copyExport(
    BuildContext context,
    WidgetRef ref,
    Uri? url,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final repository = await ref.read(channelRepositoryProvider.future);
    final text = url?.toString() ?? await repository.exportCalendar(feed.id);
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          url == null
              ? 'Calendrier copié. L’adresse en ligne sera disponible avec '
                    'l’hébergement cloud.'
              : 'Lien copié : collez-le dans l’extranet ${feed.channel.label}.',
        ),
      ),
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final repository = await ref.read(channelRepositoryProvider.future);
    if (!context.mounted) return;
    await runHotelAction(
      context,
      ref,
      (_) => repository.removeFeed(feed.id),
      success: 'Lien retiré. Les réservations importées restent au planning.',
    );
  }

  static String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
}

/// Canaux proposés pour un lien iCal.
const List<ReservationSource> channelChoices = [
  ReservationSource.bookingCom,
  ReservationSource.expedia,
  ReservationSource.other,
];

class ChannelFeedDialog extends ConsumerStatefulWidget {
  const ChannelFeedDialog({this.feed, super.key});

  final ChannelFeed? feed;

  @override
  ConsumerState<ChannelFeedDialog> createState() => _ChannelFeedDialogState();
}

class _ChannelFeedDialogState extends ConsumerState<ChannelFeedDialog> {
  late String? _roomId = widget.feed?.roomId;
  late ReservationSource _channel =
      widget.feed?.channel ?? ReservationSource.bookingCom;
  late final _url = TextEditingController(text: widget.feed?.importUrl);

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rooms = ref.watch(roomsProvider).value ?? const <Room>[];
    return AlertDialog(
      title: Text(
        widget.feed == null ? 'Relier une chambre' : 'Modifier le lien',
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              key: const Key('channel-room'),
              initialValue: _roomId,
              decoration: const InputDecoration(labelText: 'Chambre'),
              items: [
                for (final r in rooms)
                  DropdownMenuItem(value: r.id, child: Text(r.number)),
              ],
              onChanged: (v) => setState(() => _roomId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ReservationSource>(
              key: const Key('channel-source'),
              initialValue: _channel,
              decoration: const InputDecoration(labelText: 'Canal'),
              items: [
                for (final c in channelChoices)
                  DropdownMenuItem(value: c, child: Text(c.label)),
              ],
              onChanged: (v) => setState(() => _channel = v ?? _channel),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('channel-url'),
              controller: _url,
              decoration: const InputDecoration(
                labelText: 'Lien iCal du canal (facultatif)',
                hintText: 'https://admin.booking.com/…/ical.ics',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const Key('channel-save'),
          onPressed: _roomId == null ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }

  Future<void> _save() async {
    final repository = await ref.read(channelRepositoryProvider.future);
    if (!mounted) return;
    final ok = await runHotelAction(
      context,
      ref,
      (_) => repository.saveFeed(
        id: widget.feed?.id,
        roomId: _roomId!,
        channel: _channel,
        importUrl: _url.text,
      ),
      success: 'Lien enregistré.',
    );
    if (ok && mounted) Navigator.pop(context);
  }
}
