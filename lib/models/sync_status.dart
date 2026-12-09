enum SyncPhase {
  idle,
  syncing,
  silentRelogin,
  synced,
  cachedOffline,
  demo,
  error,
}

class DiagnosticEntry {
  final DateTime timestamp;
  final String category;
  final String message;
  final bool isError;

  const DiagnosticEntry({
    required this.timestamp,
    required this.category,
    required this.message,
    this.isError = false,
  });
}
