/// Spytify Ferrum release version displayed across the desktop and mobile UI.
///
/// Keep this in sync with `pubspec.yaml` and `ferrum-core/Cargo.toml`.
const String kSpytifyFerrumVersion = '0.1.0-beta.1';
const String kSpytifyFerrumDisplayVersion = 'v$kSpytifyFerrumVersion';

/// Compact label used in the narrow mobile header.
final String kSpytifyFerrumMobileBadge =
    kSpytifyFerrumVersion.contains('-beta.')
    ? 'Beta'
    : kSpytifyFerrumDisplayVersion;
