import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Whether [url] is something the player can actually open: a non-empty
/// absolute http(s) URL. (Scene clips + exports are served from GCS over https.)
bool isPlayableVideoUrl(String? url) {
  if (url == null) return false;
  final trimmed = url.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed);
  return uri != null &&
      uri.hasScheme &&
      (uri.isScheme('http') || uri.isScheme('https')) &&
      uri.host.isNotEmpty;
}

/// A lazy, web-safe inline video player for a single clip or export.
///
/// It renders a poster (the scene keyframe or a neutral panel) with a play
/// affordance and only builds the heavy [VideoPlayerController] + [ChewieController]
/// when the user taps — so a detail page showing several clips never spins up a
/// controller per card up front. Both plugins are web-safe (no `dart:io`); on an
/// unsupported source it degrades to the poster with a message.
class InlineVideoPlayer extends StatefulWidget {
  const InlineVideoPlayer({
    super.key,
    required this.url,
    required this.aspectRatio,
    this.posterUrl,
  });

  final String url;
  final double aspectRatio;
  final String? posterUrl;

  @override
  State<InlineVideoPlayer> createState() => _InlineVideoPlayerState();
}

class _InlineVideoPlayerState extends State<InlineVideoPlayer> {
  VideoPlayerController? _video;
  ChewieController? _chewie;
  bool _loading = false;
  Object? _error;

  @override
  void dispose() {
    _chewie?.dispose();
    _video?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading || _chewie != null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final video = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    try {
      await video.initialize();
      if (!mounted) {
        await video.dispose();
        return;
      }
      final chewie = ChewieController(
        videoPlayerController: video,
        autoPlay: true,
        looping: false,
        allowFullScreen: true,
        aspectRatio: widget.aspectRatio,
      );
      setState(() {
        _video = video;
        _chewie = chewie;
        _loading = false;
      });
    } catch (error) {
      await video.dispose();
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AspectRatio(
        aspectRatio: widget.aspectRatio,
        child: _chewie != null
            ? Chewie(controller: _chewie!)
            : _poster(context),
      ),
    );
  }

  Widget _poster(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.posterUrl != null && widget.posterUrl!.isNotEmpty)
          Image.network(
            widget.posterUrl!,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) =>
                Container(color: theme.colorScheme.surfaceContainerHighest),
          )
        else
          Container(color: theme.colorScheme.surfaceContainerHighest),
        Container(color: Colors.black26),
        Center(child: _overlay(theme)),
      ],
    );
  }

  Widget _overlay(ThemeData theme) {
    if (_loading) {
      return const SizedBox(
        width: 36,
        height: 36,
        child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white),
      );
    }
    if (_error != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: Colors.white, size: 32),
          const SizedBox(height: 4),
          Text(
            'Could not play clip',
            style: theme.textTheme.labelSmall?.copyWith(color: Colors.white),
          ),
          TextButton(
            onPressed: _load,
            child: const Text('Retry', style: TextStyle(color: Colors.white)),
          ),
        ],
      );
    }
    return IconButton(
      tooltip: 'Play',
      iconSize: 44,
      onPressed: _load,
      icon: Icon(
        Icons.play_circle_fill,
        color: Colors.white.withValues(alpha: 0.92),
      ),
    );
  }
}
