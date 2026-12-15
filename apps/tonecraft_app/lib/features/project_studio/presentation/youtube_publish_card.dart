import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:url_launcher/url_launcher.dart';

import 'project_providers.dart';

/// Publish the finished video straight to the creator's YouTube channel, now or
/// scheduled. Safe by default: private, nothing assumed about kids' content, and a
/// confirmation before anything goes live.
class YoutubePublishCard extends ConsumerStatefulWidget {
  const YoutubePublishCard({
    required this.projectId,
    required this.outputs,
    required this.title,
    required this.description,
    required this.tags,
    super.key,
  });

  final String projectId;
  final ProjectOutputs outputs;

  /// The details edited above, read at the moment of publishing.
  final String Function() title;
  final String Function() description;
  final List<String> Function() tags;

  @override
  ConsumerState<YoutubePublishCard> createState() => _YoutubePublishCardState();
}

class _YoutubePublishCardState extends ConsumerState<YoutubePublishCard> {
  YoutubeLinkStatus? _link;
  String? _loadError;
  bool _busy = false;
  bool _showShort = true;
  bool? _madeForKids;
  YoutubePrivacy _privacy = YoutubePrivacy.private;
  DateTime? _publishAt;
  PublishedVideo? _published;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  YoutubePublishRepository get _repo =>
      ref.read(youtubePublishRepositoryProvider);

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _refresh() async {
    final res = await _repo.status();
    if (!mounted) return;
    setState(() {
      switch (res) {
        case Ok<YoutubeLinkStatus>(:final value):
          _link = value;
          _loadError = null;
        case Err<YoutubeLinkStatus>(:final failure):
          _loadError = failure.message;
      }
    });
  }

  Future<void> _connect() async {
    setState(() => _busy = true);
    final res = await _repo.connect();
    if (!mounted) return;
    setState(() => _busy = false);
    switch (res) {
      case Ok<String>(:final value):
        final ok = await launchUrl(
          Uri.parse(value),
          mode: LaunchMode.externalApplication,
        );
        if (!ok && mounted) _toast('Could not open the YouTube sign-in page.');
      case Err<String>(:final failure):
        _toast(failure.message);
    }
  }

  Future<void> _disconnect() async {
    setState(() => _busy = true);
    final res = await _repo.disconnect();
    if (!mounted) return;
    setState(() => _busy = false);
    if (res case Err<void>(:final failure)) {
      _toast(failure.message);
      return;
    }
    await _refresh();
  }

  ProjectOutput? get _video =>
      (_showShort ? widget.outputs.short9x16 : widget.outputs.long16x9) ??
      widget.outputs.short9x16 ??
      widget.outputs.long16x9;

  Future<void> _pickSchedule() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _publishAt ?? now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_publishAt ?? now),
    );
    if (time == null || !mounted) return;
    setState(
      () => _publishAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  String? get _blocker {
    if (_video == null) return 'Make the final video first.';
    if (widget.title().trim().isEmpty) {
      return 'Write the title and description above first.';
    }
    if (_madeForKids == null) return 'Say whether this video is made for kids.';
    final at = _publishAt;
    if (at != null &&
        !at.isAfter(DateTime.now().add(const Duration(minutes: 16)))) {
      return 'Pick a time at least 15 minutes from now.';
    }
    return null;
  }

  Future<void> _publish() async {
    final video = _video;
    if (video == null || _blocker != null) return;
    final scheduled = _publishAt != null;
    final goesPublic = !scheduled && _privacy == YoutubePrivacy.public;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          goesPublic ? 'Publish publicly now?' : 'Upload to YouTube?',
        ),
        content: Text(
          scheduled
              ? 'It uploads as private and YouTube makes it public on '
                    '${MaterialLocalizations.of(ctx).formatFullDate(_publishAt!)} at '
                    '${TimeOfDay.fromDateTime(_publishAt!).format(ctx)}.'
              : goesPublic
              ? 'Anyone can watch it as soon as it finishes processing. This '
                    'cannot be undone from here.'
              : 'It uploads as ${_privacy.label.toLowerCase()}. You can change '
                    'who sees it later in YouTube Studio.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('confirm-publish'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(goesPublic ? 'Publish' : 'Upload'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final res = await _repo.publish(
      YoutubePublishRequest(
        projectId: widget.projectId,
        videoUrl: video.url,
        title: widget.title().trim(),
        description: widget.description().trim(),
        tags: widget.tags(),
        privacy: scheduled ? YoutubePrivacy.private : _privacy,
        madeForKids: _madeForKids,
        publishAt: _publishAt,
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (res) {
      case Ok<PublishedVideo>(:final value):
        setState(() => _published = value);
      case Err<PublishedVideo>(:final failure):
        if (failure.code == 'youtube_reauth' ||
            failure.code == 'youtube_not_connected') {
          await _refresh();
        }
        if (mounted) _toast(failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final link = _link;
    return Card(
      key: const ValueKey('youtube-publish'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Publish to YouTube', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Uploads the final video with the title, description and tags '
              'above. Private unless you choose otherwise.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_loadError != null)
              Text(
                _loadError!,
                style: TextStyle(color: theme.colorScheme.error),
              )
            else if (link == null)
              const LinearProgressIndicator()
            else if (!link.configured)
              Text(
                'YouTube publishing is not set up on this server yet.',
                key: const ValueKey('youtube-not-configured'),
                style: theme.textTheme.bodyMedium,
              )
            else if (!link.connected) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('youtube-connect'),
                    onPressed: _busy ? null : _connect,
                    icon: const Icon(Icons.link, size: 18),
                    label: const Text('Connect YouTube'),
                  ),
                  OutlinedButton(
                    key: const ValueKey('youtube-refresh'),
                    onPressed: _busy ? null : _refresh,
                    child: const Text('I’ve connected — check again'),
                  ),
                ],
              ),
            ] else
              ..._form(theme),
          ],
        ),
      ),
    );
  }

  List<Widget> _form(ThemeData theme) {
    final published = _published;
    final both =
        widget.outputs.short9x16 != null && widget.outputs.long16x9 != null;
    final blocker = _blocker;
    return [
      if (both)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SegmentedButton<bool>(
            key: const ValueKey('youtube-video'),
            segments: const [
              ButtonSegment(value: true, label: Text('9:16 Short')),
              ButtonSegment(value: false, label: Text('16:9 video')),
            ],
            selected: {_showShort},
            onSelectionChanged: (s) => setState(() => _showShort = s.first),
          ),
        ),
      Text('Is this video made for kids?', style: theme.textTheme.labelLarge),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            key: const ValueKey('kids-yes'),
            label: const Text('Yes, made for kids'),
            selected: _madeForKids == true,
            onSelected: (_) => setState(() => _madeForKids = true),
          ),
          ChoiceChip(
            key: const ValueKey('kids-no'),
            label: const Text('No'),
            selected: _madeForKids == false,
            onSelected: (_) => setState(() => _madeForKids = false),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Text('Who can watch', style: theme.textTheme.labelLarge),
      const SizedBox(height: 6),
      SegmentedButton<YoutubePrivacy>(
        key: const ValueKey('youtube-privacy'),
        segments: [
          for (final p in YoutubePrivacy.values)
            ButtonSegment(value: p, label: Text(p.label)),
        ],
        selected: {_publishAt != null ? YoutubePrivacy.private : _privacy},
        onSelectionChanged: _publishAt != null
            ? null
            : (s) => setState(() => _privacy = s.first),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: Text(
              _publishAt == null
                  ? 'Publish when it finishes uploading'
                  : 'Goes public ${MaterialLocalizations.of(context).formatShortDate(_publishAt!)} '
                        '${TimeOfDay.fromDateTime(_publishAt!).format(context)}',
              style: theme.textTheme.bodyMedium,
            ),
          ),
          if (_publishAt != null)
            TextButton(
              key: const ValueKey('youtube-clear-schedule'),
              onPressed: () => setState(() => _publishAt = null),
              child: const Text('Clear'),
            ),
          OutlinedButton.icon(
            key: const ValueKey('youtube-schedule'),
            onPressed: _pickSchedule,
            icon: const Icon(Icons.schedule, size: 18),
            label: Text(_publishAt == null ? 'Schedule' : 'Change'),
          ),
        ],
      ),
      if (_publishAt != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'A scheduled video uploads as private, then YouTube makes it public.',
            style: theme.textTheme.bodySmall,
          ),
        ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.icon(
            key: const ValueKey('youtube-publish-button'),
            onPressed: _busy || blocker != null ? null : _publish,
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_outlined, size: 18),
            label: Text(
              _busy
                  ? 'Uploading…'
                  : _publishAt != null
                  ? 'Schedule on YouTube'
                  : 'Upload to YouTube',
            ),
          ),
          TextButton(
            key: const ValueKey('youtube-disconnect'),
            onPressed: _busy ? null : _disconnect,
            child: const Text('Disconnect'),
          ),
        ],
      ),
      if (blocker != null && !_busy)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(blocker, style: theme.textTheme.bodySmall),
        ),
      if (published != null) ...[
        const SizedBox(height: 12),
        _Result(
          published: published,
          asked: _privacy,
          scheduled: _publishAt != null,
        ),
      ],
    ];
  }
}

class _Result extends StatelessWidget {
  const _Result({
    required this.published,
    required this.asked,
    required this.scheduled,
  });

  final PublishedVideo published;
  final YoutubePrivacy asked;
  final bool scheduled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // YouTube forces an API project that hasn't passed its audit to private. Say so
    // plainly rather than implying the video is live.
    final lockedPrivate =
        !scheduled &&
        asked != YoutubePrivacy.private &&
        published.privacyStatus == 'private';
    return Container(
      key: const ValueKey('youtube-result'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            scheduled
                ? 'Uploaded — scheduled.'
                : 'Uploaded as ${published.privacyStatus}.',
            style: theme.textTheme.titleSmall,
          ),
          if (lockedPrivate)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'You asked for ${asked.label.toLowerCase()}, but YouTube kept it '
                'private. Uploads from an API project stay private until YouTube '
                'approves its compliance audit.',
                key: const ValueKey('youtube-locked-private'),
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 6),
          TextButton.icon(
            key: const ValueKey('youtube-open'),
            onPressed: () => launchUrl(
              Uri.parse(published.url),
              mode: LaunchMode.externalApplication,
            ),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: Text(published.url),
          ),
        ],
      ),
    );
  }
}
