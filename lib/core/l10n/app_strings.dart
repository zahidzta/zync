/// Centralized UI strings so copy stays consistent and ready for localization.
class AppStrings {
  /// Creates a string bundle with explicit values.
  const AppStrings({
    required this.appTitle,
    required this.appTagline,
    required this.noDevicesConnected,
    required this.localNetworkOnlyHint,
    required this.hostScreenTitle,
    required this.remoteScreenTitle,
    required this.serverRunning,
    required this.serverStopped,
    required this.startServer,
    required this.stopServer,
    required this.listeningOnPort,
    required this.localIpAddressesLabel,
    required this.noLocalIpFound,
    required this.usbReverseHint,
    required this.certFingerprintLabel,
    required this.mdnsAdvertisingLabel,
    required this.addDeviceAction,
    required this.pairedDevicesTitle,
    required this.noPairedDevices,
    required this.onlineBadge,
    required this.offlineBadge,
    required this.revokeAction,
    required this.localWindowsMediaTitle,
    required this.noActiveMedia,
    required this.unknownArtist,
    required this.activityLogTitle,
    required this.noEventsYet,
    required this.hostPairingDialogTitle,
    required this.hostPairingInstruction,
    required this.pairingCodeLabel,
    required this.pairingExpiresIn,
    required this.regenerateCodeAction,
    required this.copyPairCodeAction,
    required this.pairCodeCopiedMessage,
    required this.pairSuccessMessage,
    required this.pairHostAddressLabel,
    required this.clientPairingDialogTitle,
    required this.scanQrAction,
    required this.qrScannerTitle,
    required this.qrScannerHint,
    required this.invalidQrMessage,
    required this.pastePairCodeLabel,
    required this.pairWithUriAction,
    required this.discoveredHostsTitle,
    required this.noHostsDiscovered,
    required this.manualOrDiscoveredTitle,
    required this.hostIpLabel,
    required this.portLabel,
    required this.enterPairingCodeLabel,
    required this.verifyAndPairAction,
    required this.confirmFingerprintTitle,
    required this.confirmFingerprintBody,
    required this.trustAndPairAction,
    required this.cancelAction,
    required this.closeAction,
    required this.connectAction,
    required this.disconnectAction,
    required this.unpairAction,
    required this.connectionStatusLabel,
    required this.statusDisconnected,
    required this.statusConnecting,
    required this.statusPairing,
    required this.statusConnected,
    required this.statusReconnecting,
    required this.statusRevoked,
    required this.revokedBannerMessage,
    required this.notificationReconnectingTitle,
    required this.notificationDisconnectedTitle,
    required this.pairedHostTitle,
    required this.noPairedHostMessage,
    required this.notificationSectionTitle,
    required this.includeSimulatedDevices,
    required this.includeSimulatedDevicesHint,
    required this.variantBTitle,
    required this.variantBDescription,
    required this.variantCTitle,
    required this.variantCDescription,
    required this.startNotification,
    required this.updateNotification,
    required this.stopNotification,
    required this.notificationActive,
    required this.notificationInactive,
    required this.grantNotificationPermission,
    required this.batteryOptimizationWarning,
    required this.openBatterySettings,
    required this.activeCarouselDeviceTitle,
    required this.noDevicesInCarousel,
    required this.windowsHostFallbackName,
    required this.androidRemoteFallbackName,
    required this.waitingForHostState,
    required this.playAction,
    required this.pauseAction,
    required this.previousTrackTooltip,
    required this.nextTrackTooltip,
    required this.previousDeviceTooltip,
    required this.nextDeviceTooltip,
    required this.carouselViewTooltip,
    required this.listViewTooltip,
    required this.settingsTitle,
    required this.backTooltip,
    required this.launchAtStartupLabel,
    required this.launchAtStartupHint,
    required this.pairTabHostTitle,
    required this.pairTabClientTitle,
    required this.trayShowHideLabel,
    required this.trayQuitLabel,
    required this.clientsConnectedSuffix,
    required this.hideToTrayTooltip,
    required this.shareThisDeviceTab,
    required this.pairWithDeviceTab,
    required this.meshActiveLabel,
    required this.meshStoppedLabel,
    required this.removeAction,
    required this.noPairedPeersMessage,
    required this.shareDeviceInstruction,
    required this.pinToNotificationTooltip,
    required this.activeInNotificationBadge,
    required this.simulatedDeviceLabel,
    required this.mediaAccessTitle,
    required this.mediaAccessHint,
    required this.grantMediaAccessAction,
    required this.linuxHostFallbackName,
    required this.leaveNetworkAction,
    required this.leaveNetworkTitle,
    required this.leaveNetworkConfirmBody,
    required this.leftNetworkMessage,
    required this.volumeLabel,
    required this.volumeUpTooltip,
    required this.volumeDownTooltip,
  });

  /// Default English string bundle.
  const AppStrings.en()
    : appTitle = 'Zync',
      appTagline = 'Local media remote control',
      noDevicesConnected = 'No devices connected',
      localNetworkOnlyHint =
          'Connect devices on the same local network to control playback.',
      hostScreenTitle = 'Zync · Windows Host',
      remoteScreenTitle = 'Zync · Android Remote',
      serverRunning = 'Secure server running (wss)',
      serverStopped = 'Server stopped',
      startServer = 'Start server',
      stopServer = 'Stop server',
      listeningOnPort = 'Port',
      localIpAddressesLabel = 'Local IPv4 addresses',
      noLocalIpFound = 'No LAN IPv4 address detected',
      usbReverseHint = 'Over USB with adb reverse: pair using 127.0.0.1',
      certFingerprintLabel = 'Certificate fingerprint',
      mdnsAdvertisingLabel = 'mDNS service (_zync._tcp) active',
      addDeviceAction = 'Add device',
      pairedDevicesTitle = 'Paired devices',
      noPairedDevices = 'No paired devices yet. Click Add device to pair.',
      onlineBadge = 'Online',
      offlineBadge = 'Offline',
      revokeAction = 'Revoke',
      localWindowsMediaTitle = 'Local Windows media session',
      noActiveMedia = 'No active media detected',
      unknownArtist = 'Unknown artist',
      activityLogTitle = 'Recent activity',
      noEventsYet = 'No events yet.',
      hostPairingDialogTitle = 'Pair a new device',
      hostPairingInstruction = 'Scan this QR code from Android or copy the pair code for another device.',
      pairingCodeLabel = 'Pairing code',
      pairingExpiresIn = 'Expires in',
      regenerateCodeAction = 'Regenerate',
      copyPairCodeAction = 'Copy pair code',
      pairCodeCopiedMessage = 'Pair code copied to clipboard.',
      pairSuccessMessage = 'Device paired successfully.',
      pairHostAddressLabel = 'Host address in QR',
      clientPairingDialogTitle = 'Add Zync host',
      scanQrAction = 'Scan QR code',
      qrScannerTitle = 'Scan Zync QR code',
      qrScannerHint = 'Point the camera at the QR code shown on your PC.',
      invalidQrMessage = 'QR code is not a valid Zync pairing code.',
      pastePairCodeLabel = 'Paste pair code (zync://pair?...)',
      pairWithUriAction = 'Pair with code string',
      discoveredHostsTitle = 'Discovered on local network (mDNS)',
      noHostsDiscovered = 'Searching local network for Zync hosts...',
      manualOrDiscoveredTitle = 'Manual or discovered host',
      hostIpLabel = 'Host IP',
      portLabel = 'Port',
      enterPairingCodeLabel = '6-digit pairing code',
      verifyAndPairAction = 'Verify & pair',
      confirmFingerprintTitle = 'Verify host certificate',
      confirmFingerprintBody =
          'Confirm this fingerprint matches the host screen before trusting:',
      trustAndPairAction = 'Trust & pair',
      cancelAction = 'Cancel',
      closeAction = 'Close',
      connectAction = 'Connect',
      disconnectAction = 'Disconnect',
      unpairAction = 'Unpair',
      connectionStatusLabel = 'Connection',
      statusDisconnected = 'Disconnected',
      statusConnecting = 'Connecting (wss)...',
      statusPairing = 'Pairing...',
      statusConnected = 'Connected (wss)',
      statusReconnecting = 'Reconnecting...',
      statusRevoked = 'Access revoked by host',
      revokedBannerMessage = 'This device was revoked by the host. Unpair and pair again to reconnect.',
      notificationReconnectingTitle = 'Connection lost — Reconnecting...',
      notificationDisconnectedTitle = 'Disconnected from host',
      pairedHostTitle = 'Paired host',
      noPairedHostMessage =
          'No paired host yet. Pair via QR code, mDNS discovery, or manual IP.',
      notificationSectionTitle = 'Android notification',
      includeSimulatedDevices = 'Include simulated devices',
      includeSimulatedDevicesHint =
          'Adds 2 mock devices to test multi-device switching and Variant C.',
      variantBTitle = 'Variant B · MediaStyle + Custom Arrows (Default)',
      variantBDescription = 'System media notification with draggable seek bar and device switch actions.',
      variantCTitle = 'Variant C · One MediaSession per Device',
      variantCDescription = 'Separate MediaStyle session per device (OS carousel on Android 11+, stacked cards on Android 10).',
      startNotification = 'Start notification',
      updateNotification = 'Refresh notification',
      stopNotification = 'Stop notification',
      notificationActive = 'Notification active',
      notificationInactive = 'Notification stopped',
      grantNotificationPermission = 'Grant notification permission',
      batteryOptimizationWarning = 'Battery optimization is active; disable it for Zync if background connections pause.',
      openBatterySettings = 'Battery settings',
      activeCarouselDeviceTitle = 'Carousel preview',
      noDevicesInCarousel = 'Pair with a device to preview controls.',
      windowsHostFallbackName = 'Windows PC',
      androidRemoteFallbackName = 'Android Remote',
      waitingForHostState = 'Waiting for Windows media state',
      playAction = 'Play',
      pauseAction = 'Pause',
      previousTrackTooltip = 'Previous track',
      nextTrackTooltip = 'Next track',
      previousDeviceTooltip = 'Previous device',
      nextDeviceTooltip = 'Next device',
      carouselViewTooltip = 'Carousel view',
      listViewTooltip = 'Vertical list view',
      settingsTitle = 'Settings & Devices',
      backTooltip = 'Back to controls',
      launchAtStartupLabel = 'Launch at startup',
      launchAtStartupHint = 'Automatically start Zync when you sign in.',
      pairTabHostTitle = 'Share this PC (QR / Code)',
      pairTabClientTitle = 'Connect to PC (Code)',
      trayShowHideLabel = 'Show / Hide Zync',
      trayQuitLabel = 'Quit Zync',
      clientsConnectedSuffix = 'connected',
      hideToTrayTooltip = 'Hide to system tray',
      shareThisDeviceTab = 'Show my QR',
      pairWithDeviceTab = 'Pair with device',
      meshActiveLabel = 'Mesh node active (wss)',
      meshStoppedLabel = 'Mesh node stopped',
      removeAction = 'Remove',
      noPairedPeersMessage = 'No paired devices yet. Tap Add device to share your QR or pair with another device.',
      shareDeviceInstruction = 'Scan this QR code from another device or enter the 6-digit code to connect.',
      pinToNotificationTooltip = 'Show in Android notification',
      activeInNotificationBadge = 'In notification',
      simulatedDeviceLabel = 'Simulated',
      mediaAccessTitle = 'Media control access',
      mediaAccessHint = 'Allow Notification Access so your PC and other paired devices can read and control media playing on this phone.',
      grantMediaAccessAction = 'Enable access',
      linuxHostFallbackName = 'Linux PC',
      leaveNetworkAction = 'Leave network',
      leaveNetworkTitle = 'Leave network?',
      leaveNetworkConfirmBody = 'Disconnect and remove all paired devices from this device. Other devices will remain connected to each other.',
      leftNetworkMessage = 'Left the network.',
      volumeLabel = 'Vol',
      volumeUpTooltip = 'Volume up',
      volumeDownTooltip = 'Volume down';

  /// Active string bundle used by the application.
  static const AppStrings current = AppStrings.en();

  /// Application display name.
  final String appTitle;

  /// Short subtitle shown under the application title.
  final String appTagline;

  /// Empty-state headline when no remote devices are linked.
  final String noDevicesConnected;

  /// Empty-state helper text explaining local-network operation.
  final String localNetworkOnlyHint;

  /// App bar title for Windows host screen.
  final String hostScreenTitle;

  /// App bar title for Android remote screen.
  final String remoteScreenTitle;

  /// Server running status label.
  final String serverRunning;

  /// Server stopped status label.
  final String serverStopped;

  /// Start server button label.
  final String startServer;

  /// Stop server button label.
  final String stopServer;

  /// Port label.
  final String listeningOnPort;

  /// Local IP list heading.
  final String localIpAddressesLabel;

  /// Empty IP list message.
  final String noLocalIpFound;

  /// Hint for testing over USB via adb reverse.
  final String usbReverseHint;

  /// Certificate fingerprint label.
  final String certFingerprintLabel;

  /// mDNS advertising indicator text.
  final String mdnsAdvertisingLabel;

  /// Button to start pairing a new device.
  final String addDeviceAction;

  /// Heading for host-side paired devices list.
  final String pairedDevicesTitle;

  /// Empty state when no clients are paired.
  final String noPairedDevices;

  /// Badge for connected paired device.
  final String onlineBadge;

  /// Badge for disconnected paired device.
  final String offlineBadge;

  /// Button to revoke a paired device.
  final String revokeAction;

  /// Windows media card heading.
  final String localWindowsMediaTitle;

  /// Fallback title when no media session is active.
  final String noActiveMedia;

  /// Fallback artist when none is reported.
  final String unknownArtist;

  /// Activity log heading.
  final String activityLogTitle;

  /// Empty activity log message.
  final String noEventsYet;

  /// Dialog title for host QR/code pairing.
  final String hostPairingDialogTitle;

  /// Guidance shown above host QR and pairing code.
  final String hostPairingInstruction;

  /// Pairing code label.
  final String pairingCodeLabel;

  /// Countdown prefix for pairing code TTL.
  final String pairingExpiresIn;

  /// Button to issue a new pairing code.
  final String regenerateCodeAction;

  /// Button to copy `zync://pair?...` string.
  final String copyPairCodeAction;

  /// Confirmation snackbar for clipboard copy.
  final String pairCodeCopiedMessage;

  /// Confirmation snackbar when a client pairs.
  final String pairSuccessMessage;

  /// Dropdown label for choosing QR host address.
  final String pairHostAddressLabel;

  /// Dialog title for adding a Zync host.
  final String clientPairingDialogTitle;

  /// Button to open camera QR scanner.
  final String scanQrAction;

  /// QR scanner screen app bar title.
  final String qrScannerTitle;

  /// QR scanner camera overlay hint.
  final String qrScannerHint;

  /// Error displayed when scanned QR is not a Zync pairing URI.
  final String invalidQrMessage;

  /// Text field label for pasting `zync://pair?...`.
  final String pastePairCodeLabel;

  /// Button to pair using pasted URI.
  final String pairWithUriAction;

  /// Discovered mDNS hosts section title.
  final String discoveredHostsTitle;

  /// Empty state while mDNS discovery searches.
  final String noHostsDiscovered;

  /// Manual IP/code section title.
  final String manualOrDiscoveredTitle;

  /// Host IP input label.
  final String hostIpLabel;

  /// Port input label.
  final String portLabel;

  /// 6-digit pairing code input label.
  final String enterPairingCodeLabel;

  /// Button to probe certificate fingerprint and confirm pairing.
  final String verifyAndPairAction;

  /// Certificate fingerprint confirmation heading.
  final String confirmFingerprintTitle;

  /// Certificate fingerprint confirmation prompt.
  final String confirmFingerprintBody;

  /// Confirm fingerprint and finish pairing button.
  final String trustAndPairAction;

  /// Cancel button label.
  final String cancelAction;

  /// Close button label.
  final String closeAction;

  /// Connect button label.
  final String connectAction;

  /// Disconnect button label.
  final String disconnectAction;

  /// Unpair / forget host button label.
  final String unpairAction;

  /// Connection status prefix.
  final String connectionStatusLabel;

  /// Disconnected status label.
  final String statusDisconnected;

  /// Connecting status label.
  final String statusConnecting;

  /// Pairing status label.
  final String statusPairing;

  /// Connected status label.
  final String statusConnected;

  /// Reconnecting status label.
  final String statusReconnecting;

  /// Revoked status label.
  final String statusRevoked;

  /// Message explaining that access was revoked by the host.
  final String revokedBannerMessage;

  /// Title shown in Android notification when connection drops and retries.
  final String notificationReconnectingTitle;

  /// Title shown in Android notification when manually/persistently disconnected.
  final String notificationDisconnectedTitle;

  /// Paired host section title.
  final String pairedHostTitle;

  /// Empty state when no host is paired.
  final String noPairedHostMessage;

  /// Notification controls card heading.
  final String notificationSectionTitle;

  /// Simulated devices toggle title.
  final String includeSimulatedDevices;

  /// Simulated devices toggle description.
  final String includeSimulatedDevicesHint;

  /// Variant B radio title.
  final String variantBTitle;

  /// Variant B description.
  final String variantBDescription;

  /// Variant C radio title.
  final String variantCTitle;

  /// Variant C description.
  final String variantCDescription;

  /// Start notification button label.
  final String startNotification;

  /// Refresh notification button label.
  final String updateNotification;

  /// Stop notification button label.
  final String stopNotification;

  /// Active foreground service badge text.
  final String notificationActive;

  /// Stopped foreground service badge text.
  final String notificationInactive;

  /// Notification permission prompt button label.
  final String grantNotificationPermission;

  /// Battery optimization advisory text.
  final String batteryOptimizationWarning;

  /// Button to open battery settings.
  final String openBatterySettings;

  /// Active carousel preview heading.
  final String activeCarouselDeviceTitle;

  /// Empty carousel message.
  final String noDevicesInCarousel;

  /// Default device name for Windows host.
  final String windowsHostFallbackName;

  /// Default device name for Android remote.
  final String androidRemoteFallbackName;

  /// Placeholder title when connected before receiving media metadata.
  final String waitingForHostState;

  /// Play transport button label.
  final String playAction;

  /// Pause transport button label.
  final String pauseAction;

  /// Tooltip for previous track button.
  final String previousTrackTooltip;

  /// Tooltip for next track button.
  final String nextTrackTooltip;

  /// Tooltip for previous device button.
  final String previousDeviceTooltip;

  /// Tooltip for next device button.
  final String nextDeviceTooltip;

  /// Tooltip for switching to carousel mode.
  final String carouselViewTooltip;

  /// Tooltip for switching to vertical list mode.
  final String listViewTooltip;

  /// Settings panel heading on desktop.
  final String settingsTitle;

  /// Back button tooltip on desktop sub-panels.
  final String backTooltip;

  /// Launch at startup toggle label.
  final String launchAtStartupLabel;

  /// Launch at startup toggle description.
  final String launchAtStartupHint;

  /// Host pairing tab label on desktop.
  final String pairTabHostTitle;

  /// Client pairing tab label on desktop.
  final String pairTabClientTitle;

  /// Tray menu item to show or hide window.
  final String trayShowHideLabel;

  /// Tray menu item to quit application.
  final String trayQuitLabel;

  /// Suffix for connected client badge count.
  final String clientsConnectedSuffix;

  /// Tooltip for hiding desktop window to tray.
  final String hideToTrayTooltip;

  /// Mesh pairing dialog tab for displaying local QR and code.
  final String shareThisDeviceTab;

  /// Mesh pairing dialog tab for scanning or entering another peer's QR/code.
  final String pairWithDeviceTab;

  /// Mesh node active status label.
  final String meshActiveLabel;

  /// Mesh node stopped status label.
  final String meshStoppedLabel;

  /// Button to remove a revoked/stale peer locally.
  final String removeAction;

  /// Empty state when no mesh peers are paired yet.
  final String noPairedPeersMessage;

  /// Guidance shown above this device's QR code and pairing code.
  final String shareDeviceInstruction;

  /// Tooltip to select a device as the active item in the Android notification.
  final String pinToNotificationTooltip;

  /// Short badge indicating which device is currently shown in the notification.
  final String activeInNotificationBadge;

  /// Short status label for simulated test devices.
  final String simulatedDeviceLabel;

  /// Heading for Android Notification Access permission required in Stage 5.
  final String mediaAccessTitle;

  /// Explanation for granting Notification Access so PCs can control Android media.
  final String mediaAccessHint;

  /// Button label to open Android Notification Access settings.
  final String grantMediaAccessAction;

  /// Fallback hostname label used on Linux desktop.
  final String linuxHostFallbackName;

  /// Action label to leave the current mesh network.
  final String leaveNetworkAction;

  /// Confirmation dialog title when leaving the mesh network.
  final String leaveNetworkTitle;

  /// Confirmation dialog body explaining what leaving the mesh network does.
  final String leaveNetworkConfirmBody;

  /// Snackbar message shown after leaving the mesh network.
  final String leftNetworkMessage;

  /// Short label prefix shown with current volume percentage.
  final String volumeLabel;

  /// Tooltip for raising volume.
  final String volumeUpTooltip;

  /// Tooltip for lowering volume.
  final String volumeDownTooltip;
}
