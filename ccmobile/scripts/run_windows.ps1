# Run ChitChat on Windows (run this on a Windows machine, not on a Mac).
# Desktop has no flavors (only Android and iOS do), so the app is picked by
# the entry point and APP_VARIANT instead.
#   .\scripts\run_windows.ps1                 messenger (default)
#   .\scripts\run_windows.ps1 business        business
# Extra arguments go to flutter run, e.g. --dart-define=USE_EMULATOR=true
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
$app = "messenger"
$extra = @($args)
if ($extra.Count -gt 0 -and ($extra[0] -eq "messenger" -or $extra[0] -eq "business")) {
  $app = $extra[0]
  $extra = $extra[1..($extra.Count - 1)]
}
flutter run -d windows -t "lib/main_$app.dart" "--dart-define=APP_VARIANT=$app" @extra
