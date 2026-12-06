import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../app_scope.dart';
import '../data/stats.dart';
import '../models.dart';
import '../share/share_card.dart';
import '../widgets/catch_tile.dart';
import '../widgets/journal.dart';
import '../widgets/moderation.dart';
import 'angler_screen.dart';
import 'art_screen.dart';
import 'edit_catch_screen.dart';
import 'fish_screen.dart';
import '../l10n.dart';

DateFormat get _timeFmt => DateFormat('d. M. yyyy HH:mm', dateLocale);

/// Detail úlovku: veľká fotka, údaje, „páči sa mi“ a komentáre.
class CatchScreen extends StatefulWidget {
  const CatchScreen({super.key, required this.catchId});
  final String catchId;

  @override
  State<CatchScreen> createState() => _CatchScreenState();
}

class _CatchScreenState extends State<CatchScreen> {
  final _commentCtrl = TextEditingController();
  List<Comment>? _comments;
  String? _commentsError;
  bool _sending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_comments == null && _commentsError == null) _loadComments();
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadComments() async {
    try {
      final list = await AppScope.of(context).loadComments(widget.catchId);
      if (mounted) setState(() => _comments = list);
    } catch (e) {
      if (mounted) setState(() => _commentsError = '$e');
    }
  }

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<void> _send() async {
    final body = _commentCtrl.text.trim();
    if (body.isEmpty) return;
    setState(() => _sending = true);
    try {
      final c = await AppScope.of(context).addComment(widget.catchId, body);
      _commentCtrl.clear();
      if (mounted) setState(() => _comments = [...?_comments, c]);
    } catch (e) {
      if (mounted) _snack(trf('Komentár sa nepodarilo odoslať: {0}', [e]));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteComment(Comment c) async {
    try {
      await AppScope.of(context).deleteComment(c);
      if (mounted) {
        setState(() => _comments = [...?_comments]..remove(c));
      }
    } catch (e) {
      if (mounted) _snack(trf('Komentár sa nepodarilo zmazať: {0}', [e]));
    }
  }

  Future<void> _toggleLike() async {
    try {
      await AppScope.of(context).toggleLike(widget.catchId);
    } catch (e) {
      if (mounted) _snack(trf('Nepodarilo sa: {0}', [e]));
    }
  }

  Future<void> _deleteCatch() async {
    final repo = AppScope.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Zmazať úlovok?')),
        content: Text(
          tr(
            'Úlovok, jeho fotka aj komentáre sa natrvalo zmažú. Ak je to '
            'jediný úlovok tejto ryby, zmizne aj ryba.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Zrušiť')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Zmazať')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final nav = Navigator.of(context);
    try {
      await repo.deleteCatch(widget.catchId);
      nav.pop();
    } catch (e) {
      if (mounted) _snack(trf('Úlovok sa nepodarilo zmazať: {0}', [e]));
    }
  }

  void _openPhoto(String path) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
        ),
        body: InteractiveViewer(
          maxScale: 6,
          child: Center(child: photoImage(path, fit: BoxFit.contain)),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context);
    final c = repo.catchById(widget.catchId);
    final fish = c == null ? null : repo.maybeFish(c.fishId);
    if (c == null || fish == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(tr('Úlovok už neexistuje.'))),
      );
    }
    final me = repo.currentAngler;
    final angler = repo.anglerById(c.anglerId);
    final water = repo.waterById(fish.waterId);
    final isMine = me?.id == c.anglerId;
    final liked = repo.isLikedByMe(c.id);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(fish.name),
        actions: [
          Builder(
            builder: (ctx) => IconButton(
              tooltip: tr('Zdieľať'),
              icon: const Icon(Icons.share_outlined),
              onPressed: () => shareCatch(ctx, c),
            ),
          ),
          IconButton(
            tooltip: tr('Šupina Art'),
            icon: const Icon(Icons.palette_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => ArtScreen(catchId: c.id)),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: tr('Ďalšie'),
            onSelected: (v) => switch (v) {
              'edit' => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EditCatchScreen(catchId: c.id),
                ),
              ),
              'delete' => _deleteCatch(),
              'report' => showReportDialog(context, catchId: c.id),
              'block' => confirmBlock(context, angler),
              _ => null,
            },
            itemBuilder: (_) => [
              if (isMine) ...[
                PopupMenuItem(
                  value: 'edit',
                  child: ListTile(
                    leading: Icon(Icons.edit_outlined),
                    title: Text(tr('Upraviť úlovok')),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: ListTile(
                    leading: Icon(Icons.delete_outline),
                    title: Text(tr('Zmazať úlovok')),
                  ),
                ),
              ] else ...[
                PopupMenuItem(
                  value: 'report',
                  child: ListTile(
                    leading: Icon(Icons.flag_outlined),
                    title: Text(tr('Nahlásiť úlovok')),
                  ),
                ),
                PopupMenuItem(
                  value: 'block',
                  child: ListTile(
                    leading: const Icon(Icons.block),
                    title: Text(trf('Zablokovať {0}', [angler.name])),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              children: [
                if (c.photoPath != null)
                  GestureDetector(
                    onTap: () => _openPhoto(c.photoPath!),
                    child: AspectRatio(
                      aspectRatio: 4 / 3,
                      child: Hero(
                        tag: 'photo-${c.id}',
                        child: photoImage(
                          c.photoPath!,
                          semanticLabel: trf('Fotka úlovku: {0}', [fish.name]),
                          cacheWidth: thumbWidth(
                            context,
                            MediaQuery.sizeOf(context).width,
                          ),
                        ),
                      ),
                    ),
                  ),
                ListTile(
                  leading: AnglerAvatar(angler: angler),
                  title: Text(angler.name),
                  subtitle: Text(
                    '${_timeFmt.format(c.caughtAt)} · ${water.name}',
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AnglerScreen(anglerId: angler.id),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.set_meal, size: 18),
                        label: Text(
                          '${fish.name} · ${speciesLabel(fish.species)}',
                        ),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => FishScreen(fishId: fish.id),
                          ),
                        ),
                      ),
                      if (c.weightKg != null) Chip(label: Text(c.weightLabel!)),
                      if (c.lengthCm != null)
                        Chip(label: Text('${dec(c.lengthCm!, 0)} cm')),
                      Chip(label: Text(c.side.label)),
                      if (c.isPrivate)
                        Chip(
                          avatar: Icon(Icons.lock, size: 16),
                          label: Text(tr('Len pre mňa')),
                        ),
                      if (repo.verified(c))
                        Tooltip(
                          message: tr(
                            'Ryba bola rozpoznaná podľa šupín už skôr '
                            'a váha sedí s jej rastom.',
                          ),
                          child: Chip(
                            avatar: Icon(
                              Icons.verified,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            label: Text(tr('Overená ryba')),
                          ),
                        ),
                    ],
                  ),
                ),
                for (final w in [
                  if (repo.weightSuspect(c))
                    tr(
                      'Váha nesedí s rastom tejto ryby podľa ostatných '
                      'úlovkov, preto sa nepočíta do rekordov.',
                    ),
                  if (c.extras.released != true)
                    ?water.ruleWarning(fish.species, c.lengthCm),
                ])
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 20,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(w)),
                      ],
                    ),
                  ),
                if (c.note != null && c.note!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Text(c.note!),
                  ),
                if (!repo.extrasFor(c).isEmpty) _JournalCard(repo.extrasFor(c)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: liked
                            ? tr('Už sa mi nepáči')
                            : tr('Páči sa mi'),
                        icon: Icon(
                          liked ? Icons.favorite : Icons.favorite_border,
                          color: liked ? Colors.red : null,
                        ),
                        onPressed: _toggleLike,
                      ),
                      Text('${repo.likeCount(c.id)}'),
                      const SizedBox(width: 16),
                      const Icon(Icons.chat_bubble_outline, size: 20),
                      const SizedBox(width: 8),
                      Text('${repo.commentCount(c.id)}'),
                    ],
                  ),
                ),
                const Divider(),
                if (_commentsError != null)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      trf('Komentáre sa nepodarilo načítať: {0}', [
                        _commentsError,
                      ]),
                    ),
                  )
                else if (_comments == null)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_comments!.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      tr('Zatiaľ bez komentárov. Napíš prvý!'),
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final k in _comments!)
                    _CommentTile(
                      comment: k,
                      canDelete: me != null && (k.authorId == me.id || isMine),
                      canReport: me != null && k.authorId != me.id,
                      onDelete: () => _deleteComment(k),
                    ),
                const SizedBox(height: 16),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentCtrl,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 500,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: tr('Napíš komentár…'),
                        counterText: '',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Odoslať'),
                    icon: _sending
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send),
                    onPressed: _sending ? null : _send,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Údaje z denníka: nástraha, montáž, hĺbka, pustená a počasie.
class _JournalCard extends StatelessWidget {
  const _JournalCard(this.e);
  final CatchExtras e;

  @override
  Widget build(BuildContext context) {
    final depth = e.depthM?.toStringAsFixed(1).replaceAll('.', ',');
    final items = <(IconData, String)>[
      if (e.bait != null)
        (
          Icons.set_meal_outlined,
          [
            e.bait!,
            ?e.flavor,
            if (e.sizeMm case final mm?) '$mm mm',
          ].join(' · '),
        ),
      if (e.rig != null) (Icons.phishing, e.rig!),
      if (e.spot case final s?) (Icons.place_outlined, s),
      if (e.distanceM case final d?)
        (Icons.straighten, trf('{0} m od brehu', [dec(d, 0)])),
      if (depth != null) (Icons.water, trf('hĺbka {0} m', [depth])),
      if (e.bottom case final b?) (Icons.layers_outlined, b),
      if (e.baiting case final b?) (Icons.grain, b),
      if (e.slingKg case final k?)
        (
          Icons.shopping_bag_outlined,
          trf('vážené vo vaku ({0} kg)', [dec(k, 2)]),
        ),
      if (e.weightEstimated) (Icons.scale, tr('váha odhadom')),
      if (e.released == true) (Icons.waves, tr('Pustená späť')),
      if (e.outOfWaterS case final s?)
        (
          Icons.timer_outlined,
          trf('Mimo vody {0}', [
            '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
          ]),
        ),
      if (e.treated == true) (Icons.healing, tr('Ošetrená')),
      if (e.injury case final i?) (Icons.medical_information_outlined, i),
    ];
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (items.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (icon, text) in items)
                    Chip(
                      avatar: Icon(icon, size: 16),
                      label: Text(text),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            if (items.isNotEmpty && e.weather != null)
              const SizedBox(height: 8),
            if (e.weather != null) WeatherSummary(e.weather!),
          ],
        ),
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.canDelete,
    required this.canReport,
    required this.onDelete,
  });
  final Comment comment;
  final bool canDelete;
  final bool canReport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final author = AppScope.of(context).anglerById(comment.authorId);
    return ListTile(
      leading: AnglerAvatar(angler: author, radius: 16),
      title: Text(author.name, style: Theme.of(context).textTheme.labelLarge),
      subtitle: Text(comment.body),
      onLongPress: canReport
          ? () => showReportDialog(context, commentId: comment.id)
          : null,
      trailing: canDelete
          ? IconButton(
              tooltip: tr('Zmazať komentár'),
              icon: const Icon(Icons.close, size: 18),
              onPressed: onDelete,
            )
          : null,
    );
  }
}
