import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../subscription/subscription_screen.dart';

/// Browsing feed. Ranked server-side by interest overlap; this screen renders
/// the order it is given and never re-sorts.
class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  Future<void> _passCard(FeedCard card) async {
    try {
      await ref.read(feedProvider.notifier).pass(card);
    } catch (e) {
      if (mounted) _snack(context, messageFor(e));
    }
  }

  Future<void> _likeCard(FeedCard card) async {
    try {
      final result = await ref.read(feedProvider.notifier).like(card);
      if (!mounted || result == null) return;
      _snack(context, result.matched ? "It's a match!" : 'Like sent.');
    } catch (e) {
      if (mounted) _snack(context, messageFor(e));
    }
  }

  Future<void> _blockCard(FeedCard card) async {
    final choice = await showModalBottomSheet<({String reason, bool block})>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SectionHeader('Report or block'),
            for (final reason in [...kReportReasons, 'Other'])
              ListTile(
                title: Text(reason),
                onTap: () => Navigator.of(sheetContext).pop((reason: reason, block: false)),
              ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.block),
              title: const Text('Block this person'),
              subtitle: const Text('Removes them from your feed and ends any match'),
              onTap: () => Navigator.of(sheetContext).pop((reason: 'Blocked', block: true)),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    try {
      if (choice.block) {
        await ref.read(feedProvider.notifier).block(card, reason: choice.reason);
      } else {
        await ref.read(apiProvider).post(
              '/reports',
              body: {'reportedId': card.userId, 'reason': choice.reason},
            );
      }
      if (mounted) _snack(context, choice.block ? 'Blocked.' : 'Thanks — we will review this.');
    } catch (e) {
      if (mounted) _snack(context, messageFor(e));
    }
  }

  static void _snack(BuildContext context, String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final feed = ref.watch(feedProvider);
    final subscription = ref.watch(subscriptionProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Discover'),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune),
            tooltip: 'Filters',
            onPressed: () => _showFilters(context, ref),
          ),
        ],
      ),
      body: Column(
        children: [
          if (subscription.valueOrNull != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tokens.spaceMd),
              child: LikeQuotaBanner(
                subscription: subscription.value!,
                onUpgrade: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SubscriptionScreen()),
                ),
              ),
            ),
          Expanded(
            child: AsyncView(
              value: feed,
              onRetry: () => ref.invalidate(feedProvider),
              isEmpty: (page) => page.cards.isEmpty,
              emptyLabel: 'No new profiles right now. Widen your filters or check back later.',
              builder: (page) => _SwipeDeck(
                cards: page.cards,
                likesAvailable: subscription.valueOrNull?.canSendLikes ?? true,
                onNearEnd: () => ref.read(feedProvider.notifier).loadMore(),
                onPass: (card) => _passCard(card),
                onLike: (card) => _likeCard(card),
                onBlock: (card) => _blockCard(card),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> _showFilters(BuildContext context, WidgetRef ref) async {
    var filters = ref.read(feedFiltersProvider);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          maxChildSize: 0.92,
          builder: (context, scrollController) => Padding(
            padding: const EdgeInsets.all(Tokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SectionHeader(
                        'Filters',
                        trailing: TextButton(
                          onPressed: () => setSheetState(() {
                            filters = filters.copyWith(clearFaith: true);
                          }),
                          child: const Text('Reset all'),
                        ),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: ListView(
                    controller: scrollController,
                    shrinkWrap: true,
                    children: [
                      const SectionHeader('Age range'),
                      RangeSlider(
                        values: RangeValues(filters.minAge.toDouble(), filters.maxAge.toDouble()),
                        min: 18,
                        max: 80,
                        divisions: 62,
                        labels: RangeLabels('${filters.minAge}', '${filters.maxAge}'),
                        onChanged: (v) => setSheetState(() => filters =
                            filters.copyWith(minAge: v.start.round(), maxAge: v.end.round())),
                      ),
                      const SectionHeader('Distance'),
                      Slider(
                        value: (filters.radiusKm ?? 200).toDouble(),
                        min: 1,
                        max: 200,
                        label: filters.radiusKm == null ? 'Any' : '${filters.radiusKm!.round()} km',
                        onChanged: (v) => setSheetState(() => filters = filters.copyWith(radiusKm: v.round())),
                      ),
                      Text(
                        filters.radiusKm == null ? 'Any distance' : 'Within ${filters.radiusKm!.round()} km',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: Tokens.spaceMd),

                      // Faith & lifestyle (gap doc #1) — values are backend enums.
                      const SectionHeader('Religious practice'),
                      _ChipPicker(
                        options: const {
                          'Strictly practising': 'strictly',
                          'Actively practising': 'actively',
                          'Occasionally practising': 'occasionally',
                          'Not practising': 'not_practising',
                        },
                        selected: filters.religiousPracticeLevel,
                        onSelect: (v) => setSheetState(() => filters = filters.copyWith(
                              religiousPracticeLevel: v,
                              clearFaith: v == filters.religiousPracticeLevel,
                            )),
                      ),
                      const SectionHeader('Sect'),
                      _ChipPicker(
                        options: const {
                          'Sunni': 'sunni',
                          'Shia': 'shia',
                          'Other': 'other',
                          'Prefer not to say': 'prefer_not_to_say',
                        },
                        selected: filters.sect,
                        onSelect: (v) => setSheetState(() => filters = filters.copyWith(
                              sect: v,
                              clearFaith: v == filters.sect,
                            )),
                      ),
                      const SectionHeader('Marital status'),
                      _ChipPicker(
                        options: const {
                          'Never married': 'never_married',
                          'Divorced': 'divorced',
                          'Separated': 'separated',
                          'Annulled': 'annulled',
                          'Widowed': 'widowed',
                        },
                        selected: filters.maritalStatus,
                        onSelect: (v) => setSheetState(() => filters = filters.copyWith(
                              maritalStatus: v,
                              clearFaith: v == filters.maritalStatus,
                            )),
                      ),
                      const SectionHeader('Education'),
                      _ChipPicker(
                        options: const {
                          'High school': 'High school',
                          'Undergraduate': 'Undergraduate',
                          'Postgraduate': 'Postgraduate',
                          'PhD': 'PhD',
                        },
                        selected: filters.education,
                        onSelect: (v) => setSheetState(() => filters = filters.copyWith(
                              education: v,
                              clearFaith: v == filters.education,
                            )),
                      ),
                      const SizedBox(height: Tokens.spaceLg),
                    ],
                  ),
                ),
                const SizedBox(height: Tokens.spaceSm),
                FilledButton(
                  onPressed: () {
                    ref.read(feedFiltersProvider.notifier).state = filters;
                    ref.invalidate(feedProvider);
                    Navigator.of(sheetContext).pop();
                  },
                  child: Text(
                    filters.activeCount > 0
                        ? 'Show results (${filters.activeCount} filters on)'
                        : 'Show results',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tinder-style deck: top card is draggable (left = pass, right = like), the
/// next two cards stack behind it for depth. Hand-rolled — no new dependency
/// for one gesture (ponytail: flutter_card_swiper if toss physics is wanted).
class _SwipeDeck extends StatelessWidget {
  const _SwipeDeck({
    required this.cards,
    required this.likesAvailable,
    required this.onNearEnd,
    required this.onPass,
    required this.onLike,
    required this.onBlock,
  });

  final List<FeedCard> cards;
  final bool likesAvailable;
  final VoidCallback onNearEnd;
  final ValueChanged<FeedCard> onPass;
  final ValueChanged<FeedCard> onLike;
  final ValueChanged<FeedCard> onBlock;

  static const _swipeThreshold = 110.0;

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) return const SizedBox.shrink();
    if (cards.length <= 2) onNearEnd(); // fire-and-forget loadMore

    return Padding(
      padding: const EdgeInsets.all(Tokens.spaceMd),
      child: LayoutBuilder(
        builder: (context, constraints) => Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            if (cards.length > 1) _DepthCard(card: cards[1], offset: 12),
            if (cards.length > 2) _DepthCard(card: cards[2], offset: 6),
            _DraggableCard(
              key: ValueKey(cards.first.userId),
              card: cards.first,
              likesAvailable: likesAvailable,
              threshold: _swipeThreshold,
              onLike: () => onLike(cards.first),
              onPass: () => onPass(cards.first),
              onBlock: () => onBlock(cards.first),
            ),
          ],
        ),
      ),
    );
  }
}

/// The draggable top card: photo + overlay + action row, keyed per profile.
class _DraggableCard extends StatefulWidget {
  const _DraggableCard({
    super.key,
    required this.card,
    required this.likesAvailable,
    required this.threshold,
    required this.onLike,
    required this.onPass,
    required this.onBlock,
  });

  final FeedCard card;
  final bool likesAvailable;
  final double threshold;
  final VoidCallback onLike;
  final VoidCallback onPass;
  final VoidCallback onBlock;

  @override
  State<_DraggableCard> createState() => _DraggableCardState();
}

class _DraggableCardState extends State<_DraggableCard> {
  double _dx = 0;
  bool _animating = false;

  Future<void> _commit(int direction) async {
    if (_animating || !mounted) return;
    _animating = true;
    setState(() => _dx = direction * widget.threshold * 4); // fly off-screen
    await Future.delayed(const Duration(milliseconds: 180));
    if (!mounted) return;
    (direction > 0 ? widget.onLike : widget.onPass)();
  }

  @override
  Widget build(BuildContext context) {
    final normalized = (_dx.abs() / widget.threshold).clamp(0.0, 1.0);
    return GestureDetector(
      onPanUpdate: (d) => setState(() => _dx += d.delta.dx),
      onPanEnd: (d) {
        if (_dx >= widget.threshold) {
          _commit(1);
        } else if (_dx <= -widget.threshold) {
          _commit(-1);
        } else {
          setState(() => _dx = 0);
        }
      },
      child: Transform.translate(
        offset: Offset(_dx, 0),
        child: Transform.rotate(
          angle: _dx / 900,
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: const BorderRadius.all(Radius.circular(Tokens.radiusLg)),
                      child: ProfilePhoto(
                        url: widget.card.primaryPhoto,
                        label: '${widget.card.displayName}, ${widget.card.age ?? ''}',
                      ),
                    ),
                    // Scrim keeps the overlay legible over any photo.
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.all(Radius.circular(Tokens.radiusLg)),
                        gradient: LinearGradient(
                          begin: Alignment.center,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black87],
                        ),
                      ),
                    ),
                    // Direction stamps fade in as the drag passes halfway.
                    Positioned(
                      top: Tokens.spaceLg,
                      left: Tokens.spaceMd,
                      child: Opacity(
                        opacity: _dx < 0 ? normalized : 0,
                        child: const _Stamp(label: 'PASS', color: Colors.redAccent),
                      ),
                    ),
                    Positioned(
                      top: Tokens.spaceLg,
                      right: Tokens.spaceMd,
                      child: Opacity(
                        opacity: _dx > 0 ? normalized : 0,
                        child: const _Stamp(label: 'LIKE', color: Colors.green),
                      ),
                    ),
                    Positioned(
                      left: Tokens.spaceMd,
                      right: Tokens.spaceMd,
                      bottom: Tokens.spaceMd,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ProfileNameBadge(
                            name: widget.card.displayName,
                            age: widget.card.age,
                            verification: widget.card.verification,
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(color: Colors.white),
                          ),
                          if (widget.card.profession != null)
                            Text(
                              widget.card.profession!,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: Colors.white70),
                            ),
                          const SizedBox(height: Tokens.spaceXs),
                          Wrap(
                            spacing: Tokens.spaceSm,
                            children: [
                              if (widget.card.sharedInterests > 0)
                                _Pill('${widget.card.sharedInterests} shared interests'),
                              if (widget.card.distanceBucket != null)
                                _Pill('${widget.card.distanceBucket} away'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Tokens.spaceSm),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _Action(icon: Icons.close, label: 'Pass', onPressed: () => _commit(-1)),
                  _Action(
                    icon: Icons.favorite,
                    label: 'Like',
                    emphasized: true,
                    onPressed: widget.likesAvailable ? () => _commit(1) : null,
                  ),
                  _Action(icon: Icons.block, label: 'Block', onPressed: widget.onBlock),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DepthCard extends StatelessWidget {
  const _DepthCard({required this.card, required this.offset});

  final FeedCard card;
  final double offset;

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: Padding(
          padding: EdgeInsets.only(bottom: offset, left: offset / 2, right: offset / 2),
          child: ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(Tokens.radiusLg)),
            child: ProfilePhoto(url: card.primaryPhoto, label: ''),
          ),
        ),
      );
}

class _Stamp extends StatelessWidget {
  const _Stamp({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          border: Border.all(color: color, width: 3),
          borderRadius: const BorderRadius.all(Radius.circular(Tokens.radiusSm)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontWeight: FontWeight.w800,
            fontSize: 20,
            letterSpacing: 2,
          ),
        ),
      );
}

/// Single-select chip row for a filter option group. Tapping the selected
/// chip again clears it (the sheet's onSelect handles that).
class _ChipPicker extends StatelessWidget {
  const _ChipPicker({
    required this.options,
    required this.selected,
    required this.onSelect,
  });

  final Map<String, String> options; // label -> backend enum value
  final String? selected;
  final ValueChanged<String?> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: Tokens.spaceSm,
      runSpacing: Tokens.spaceSm,
      children: [
        for (final entry in options.entries)
          ChoiceChip(
            label: Text(entry.key),
            selected: selected == entry.value,
            selectedColor: scheme.primaryContainer,
            onSelected: (_) => onSelect(selected == entry.value ? null : entry.value),
          ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: Tokens.spaceSm, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white24,
          borderRadius: const BorderRadius.all(Radius.circular(Tokens.radiusLg)),
        ),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12)),
      );
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final disabled = onPressed == null;
    final background = disabled
        ? scheme.surfaceContainerHighest
        : emphasized
            ? scheme.primary
            : scheme.surfaceContainerHigh;
    final foreground = disabled
        ? scheme.onSurfaceVariant
        : emphasized
            ? scheme.onPrimary
            : scheme.onSurface;

    return Semantics(
      button: true,
      enabled: !disabled,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton.filled(
            onPressed: onPressed,
            icon: Icon(icon),
            style: IconButton.styleFrom(
              backgroundColor: background,
              foregroundColor: foreground,
              minimumSize: const Size(56, 56),
            ),
          ),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      ),
    );
  }
}