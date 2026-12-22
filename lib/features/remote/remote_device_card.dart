import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/l10n/app_strings.dart';
import '../../core/media/media_models.dart';
import '../../core/network/zync_mesh_node.dart';
import '../../core/protocol/zync_protocol.dart';

/// Vertical-list media control card for a single remote or simulated device on Android.
class RemoteDeviceCard extends StatefulWidget {
  /// Creates a mobile remote-control card for [device].
  const RemoteDeviceCard({
    required this.device,
    required this.platform,
    required this.status,
    required this.isActiveInNotification,
    required this.showNotificationPin,
    required this.onCommand,
    this.hostLabel,
    this.onPinToNotification,
    this.onReconnect,
    this.onRevoke,
    this.onRemove,
    this.strings = AppStrings.current,
    super.key,
  });

  /// Media snapshot rendered by this card.
  final RemoteDeviceMedia device;

  /// Device platform (`windows`, `linux`, or `android`).
  final String platform;

  /// Current mesh connection status.
  final PeerConnectionStatus status;

  /// Optional `host:port` label displayed in the subtitle.
  final String? hostLabel;

  /// Whether this device is the currently selected item in the Android notification.
  final bool isActiveInNotification;

  /// Whether to show the pin-to-notification indicator/button.
  final bool showNotificationPin;

  /// Dispatches a media transport command (including seek).
  final void Function(RemoteMediaAction action, {Duration? position}) onCommand;

  /// Selects this device in the Android notification carousel.
  final VoidCallback? onPinToNotification;

  /// Retries connection when the peer is offline or reconnecting.
  final VoidCallback? onReconnect;

  /// Revokes a paired peer.
  final VoidCallback? onRevoke;

  /// Removes a revoked peer locally.
  final VoidCallback? onRemove;

  /// Centralized UI copy.
  final AppStrings strings;

  @override
  State<RemoteDeviceCard> createState() => _RemoteDeviceCardState();
}

class _RemoteDeviceCardState extends State<RemoteDeviceCard> {
  double? _dragMs;

  @override
  void didUpdateWidget(covariant RemoteDeviceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.device.deviceId != widget.device.deviceId) {
      _dragMs = null;
    }
  }

  IconData _platformIcon() {
    switch (widget.platform) {
      case 'android':
        return Icons.smartphone;
      case 'windows':
      case 'linux':
        return Icons.computer;
      default:
        return Icons.devices;
    }
  }

  String _statusLabel(AppStrings s) {
    switch (widget.status) {
      case PeerConnectionStatus.connected:
        return s.statusConnected;
      case PeerConnectionStatus.connecting:
        return s.statusConnecting;
      case PeerConnectionStatus.reconnecting:
        return s.statusReconnecting;
      case PeerConnectionStatus.offline:
        return s.statusDisconnected;
      case PeerConnectionStatus.revoked:
        return s.statusRevoked;
    }
  }

  Color _statusColor(ThemeData theme) {
    switch (widget.status) {
      case PeerConnectionStatus.connected:
        return theme.colorScheme.primary;
      case PeerConnectionStatus.connecting:
      case PeerConnectionStatus.reconnecting:
        return theme.colorScheme.tertiary;
      case PeerConnectionStatus.offline:
      case PeerConnectionStatus.revoked:
        return theme.colorScheme.error;
    }
  }

  String _formatDuration(Duration value) {
    final totalSeconds = value.inSeconds < 0 ? 0 : value.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final theme = Theme.of(context);
    final media = widget.device.state;
    final isRevoked = widget.status == PeerConnectionStatus.revoked;
    final isInteractive = widget.status == PeerConnectionStatus.connected;

    final isPlaying = media.status == PlaybackStatus.playing;
    final caps = media.capabilities;
    final durationMs = media.duration.inMilliseconds;
    final estimated = media.estimatedPositionAt(DateTime.now().toUtc());
    final clampedPosMs = durationMs > 0
        ? estimated.inMilliseconds.clamp(0, durationMs).toDouble()
        : 0.0;
    final sliderValue = _dragMs != null && durationMs > 0
        ? _dragMs!.clamp(0.0, durationMs.toDouble()).toDouble()
        : clampedPosMs;
    final canSeek = isInteractive && caps.canSeek && durationMs > 0;
    final canPlayPause =
        isInteractive &&
        (isPlaying ? caps.canPause : caps.canPlay || caps.canPause);
    final canPrev = isInteractive && caps.canSkipPrevious;
    final canNext = isInteractive && caps.canSkipNext;

    final subtitleParts = <String>[
      _statusLabel(s),
      if (widget.hostLabel != null && widget.hostLabel!.isNotEmpty)
        widget.hostLabel!,
    ];

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_platformIcon(), size: 20, color: _statusColor(theme)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.device.deviceName,
                        style: theme.textTheme.titleSmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        subtitleParts.join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _statusColor(theme),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (widget.showNotificationPin && !isRevoked)
                  IconButton(
                    tooltip: widget.isActiveInNotification
                        ? s.activeInNotificationBadge
                        : s.pinToNotificationTooltip,
                    onPressed: widget.isActiveInNotification
                        ? null
                        : widget.onPinToNotification,
                    icon: Icon(
                      widget.isActiveInNotification
                          ? Icons.notifications_active
                          : Icons.notifications_none,
                      size: 20,
                      color: widget.isActiveInNotification
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                if ((widget.status == PeerConnectionStatus.offline ||
                        widget.status == PeerConnectionStatus.reconnecting) &&
                    widget.onReconnect != null)
                  IconButton(
                    tooltip: s.connectAction,
                    onPressed: widget.onReconnect,
                    icon: const Icon(Icons.refresh, size: 20),
                  ),
                if (widget.onRevoke != null || widget.onRemove != null)
                  PopupMenuButton<String>(
                    tooltip: isRevoked ? s.removeAction : s.revokeAction,
                    onSelected: (value) {
                      if (value == 'revoke') {
                        widget.onRevoke?.call();
                      } else if (value == 'remove') {
                        widget.onRemove?.call();
                      }
                    },
                    itemBuilder: (_) => <PopupMenuEntry<String>>[
                      if (isRevoked && widget.onRemove != null)
                        PopupMenuItem<String>(
                          value: 'remove',
                          child: Text(s.removeAction),
                        )
                      else if (!isRevoked && widget.onRevoke != null)
                        PopupMenuItem<String>(
                          value: 'revoke',
                          child: Text(s.revokeAction),
                        ),
                    ],
                  ),
              ],
            ),
            if (isRevoked) ...[
              const SizedBox(height: 10),
              Text(
                s.revokedBannerMessage,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
              if (widget.onRemove != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    onPressed: widget.onRemove,
                    child: Text(s.removeAction),
                  ),
                ),
              ],
            ] else ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  _ArtworkThumbnail(bytes: media.artworkBytes),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (media.title ?? '').isNotEmpty
                              ? media.title!
                              : s.noActiveMedia,
                          style: theme.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          (media.artist ?? '').isNotEmpty
                              ? media.artist!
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
              const SizedBox(height: 8),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 14,
                  ),
                ),
                child: Slider(
                  value: durationMs > 0 ? sliderValue : 0.0,
                  max: durationMs > 0 ? durationMs.toDouble() : 1.0,
                  onChanged: canSeek
                      ? (value) {
                          setState(() {
                            _dragMs = value;
                          });
                        }
                      : null,
                  onChangeEnd: canSeek
                      ? (value) {
                          setState(() {
                            _dragMs = null;
                          });
                          widget.onCommand(
                            RemoteMediaAction.seek,
                            position: Duration(milliseconds: value.round()),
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
                        Duration(milliseconds: sliderValue.round()),
                      ),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      _formatDuration(media.duration),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: s.previousTrackTooltip,
                    onPressed: canPrev
                        ? () => widget.onCommand(RemoteMediaAction.previous)
                        : null,
                    icon: const Icon(Icons.skip_previous),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.tonalIcon(
                    onPressed: canPlayPause
                        ? () => widget.onCommand(
                            RemoteMediaAction.togglePlayPause,
                          )
                        : null,
                    icon: Icon(isPlaying ? Icons.pause : Icons.play_arrow),
                    label: Text(isPlaying ? s.pauseAction : s.playAction),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    tooltip: s.nextTrackTooltip,
                    onPressed: canNext
                        ? () => widget.onCommand(RemoteMediaAction.next)
                        : null,
                    icon: const Icon(Icons.skip_next),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: s.volumeDownTooltip,
                    onPressed: isInteractive
                        ? () => widget.onCommand(RemoteMediaAction.volumeDown)
                        : null,
                    icon: const Icon(Icons.volume_down),
                  ),
                  Text(
                    media.volumePercent != null
                        ? '${s.volumeLabel} ${media.volumePercent}%'
                        : '${s.volumeLabel} --',
                    style: theme.textTheme.labelMedium,
                  ),
                  IconButton(
                    tooltip: s.volumeUpTooltip,
                    onPressed: isInteractive
                        ? () => widget.onCommand(RemoteMediaAction.volumeUp)
                        : null,
                    icon: const Icon(Icons.volume_up),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ArtworkThumbnail extends StatelessWidget {
  const _ArtworkThumbnail({required this.bytes});

  final Uint8List? bytes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final raw = bytes;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 56,
        height: 56,
        color: theme.colorScheme.surfaceContainerHighest,
        child: raw != null && raw.isNotEmpty
            ? Image.memory(
                raw,
                width: 56,
                height: 56,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Icon(
                  Icons.music_note,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            : Icon(Icons.music_note, color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
