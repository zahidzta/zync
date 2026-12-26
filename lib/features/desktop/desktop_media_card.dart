import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/media/media_models.dart';
import '../../core/protocol/zync_protocol.dart';

/// Compact notification-inspired media card for Carousel and List desktop views.
class DesktopMediaCard extends StatefulWidget {
  /// Creates a compact media card for [device].
  const DesktopMediaCard({
    super.key,
    required this.device,
    this.strings = AppStrings.current,
    this.showDeviceArrows = false,
    this.onPreviousDevice,
    this.onNextDevice,
    this.onPreviousTrack,
    this.onTogglePlayPause,
    this.onNextTrack,
    this.onSeek,
    this.onVolumeDown,
    this.onVolumeUp,
  });

  /// Media snapshot and metadata for this device.
  final RemoteDeviceMedia device;

  /// Centralized UI copy.
  final AppStrings strings;

  /// Whether left/right device switching arrows should be rendered.
  final bool showDeviceArrows;

  /// Called when the left device-switch arrow is tapped.
  final VoidCallback? onPreviousDevice;

  /// Called when the right device-switch arrow is tapped.
  final VoidCallback? onNextDevice;

  /// Called when previous-track is tapped.
  final VoidCallback? onPreviousTrack;

  /// Called when play/pause is tapped.
  final VoidCallback? onTogglePlayPause;

  /// Called when next-track is tapped.
  final VoidCallback? onNextTrack;

  /// Called when the user finishes dragging the seek slider.
  final ValueChanged<Duration>? onSeek;

  /// Called when volume-down is tapped.
  final VoidCallback? onVolumeDown;

  /// Called when volume-up is tapped.
  final VoidCallback? onVolumeUp;

  @override
  State<DesktopMediaCard> createState() => _DesktopMediaCardState();
}

class _DesktopMediaCardState extends State<DesktopMediaCard> {
  double? _draggingMs;

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final theme = Theme.of(context);
    final state = widget.device.state;
    final isPlaying = state.status == PlaybackStatus.playing;
    final estimatedPos = state.estimatedPositionAt(DateTime.now().toUtc());
    final durationMs = state.duration.inMilliseconds.toDouble();
    final currentMs = (_draggingMs ?? estimatedPos.inMilliseconds.toDouble())
        .clamp(0.0, durationMs > 0 ? durationMs : 1.0);
    final canSeek =
        durationMs > 0 && state.capabilities.canSeek && widget.onSeek != null;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            if (widget.showDeviceArrows)
              IconButton(
                tooltip: s.previousDeviceTooltip,
                visualDensity: VisualDensity.compact,
                onPressed: widget.onPreviousDevice,
                icon: const Icon(Icons.chevron_left),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _ArtworkThumbnail(state: state),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.device.deviceName,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                (state.title ?? '').isNotEmpty
                                    ? state.title!
                                    : s.noActiveMedia,
                                style: theme.textTheme.titleSmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                (state.artist ?? '').isNotEmpty
                                    ? state.artist!
                                    : s.unknownArtist,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 5,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 11,
                        ),
                      ),
                      child: Slider(
                        value: durationMs > 0 ? currentMs : 0.0,
                        min: 0.0,
                        max: durationMs > 0 ? durationMs : 1.0,
                        onChangeStart: canSeek
                            ? (value) {
                                setState(() {
                                  _draggingMs = value;
                                });
                              }
                            : null,
                        onChanged: canSeek
                            ? (value) {
                                setState(() {
                                  _draggingMs = value;
                                });
                              }
                            : null,
                        onChangeEnd: canSeek
                            ? (value) {
                                setState(() {
                                  _draggingMs = null;
                                });
                                widget.onSeek?.call(
                                  Duration(milliseconds: value.round()),
                                );
                              }
                            : null,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatDuration(
                              Duration(milliseconds: currentMs.round()),
                            ),
                            style: theme.textTheme.labelSmall,
                          ),
                          Text(
                            state.status.name.toUpperCase(),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            _formatDuration(state.duration),
                            style: theme.textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: s.previousTrackTooltip,
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onPreviousTrack,
                          icon: const Icon(Icons.skip_previous, size: 22),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                          ),
                          onPressed: widget.onTogglePlayPause,
                          icon: Icon(
                            isPlaying ? Icons.pause : Icons.play_arrow,
                            size: 20,
                          ),
                          label: Text(isPlaying ? s.pauseAction : s.playAction),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: s.nextTrackTooltip,
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onNextTrack,
                          icon: const Icon(Icons.skip_next, size: 22),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: s.volumeDownTooltip,
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onVolumeDown,
                          icon: const Icon(Icons.volume_down, size: 18),
                        ),
                        Text(
                          state.volumePercent != null
                              ? '${s.volumeLabel} ${state.volumePercent}%'
                              : '${s.volumeLabel} --',
                          style: theme.textTheme.labelSmall,
                        ),
                        IconButton(
                          tooltip: s.volumeUpTooltip,
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onVolumeUp,
                          icon: const Icon(Icons.volume_up, size: 18),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (widget.showDeviceArrows)
              IconButton(
                tooltip: s.nextDeviceTooltip,
                visualDensity: VisualDensity.compact,
                onPressed: widget.onNextDevice,
                icon: const Icon(Icons.chevron_right),
              ),
          ],
        ),
      ),
    );
  }

  String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

class _ArtworkThumbnail extends StatelessWidget {
  const _ArtworkThumbnail({required this.state});

  final MediaState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bytes = state.artworkBytes;

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 48,
        height: 48,
        color: theme.colorScheme.surfaceContainerHighest,
        child: bytes != null && bytes.isNotEmpty
            ? Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    Icon(Icons.music_note, color: theme.colorScheme.primary),
              )
            : Icon(Icons.music_note, color: theme.colorScheme.primary),
      ),
    );
  }
}
