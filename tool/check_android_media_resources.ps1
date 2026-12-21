param(
    [Parameter(Mandatory)][string]$Apk,
    [string]$Aapt = 'aapt'
)
$ErrorActionPreference = 'Stop'
$resources = & $Aapt dump resources (Resolve-Path -LiteralPath $Apk).Path
if ($LASTEXITCODE -ne 0) { throw 'Cannot read APK resources' }
$required = @(
    'ic_stat_audio', 'audio_service_play_arrow', 'audio_service_pause',
    'audio_service_stop', 'audio_service_skip_previous', 'audio_service_skip_next',
    'audio_service_fast_rewind', 'audio_service_fast_forward'
)
$missing = foreach ($icon in $required) {
    if (!($resources -match ":drawable/$icon\b")) { $icon }
}
if ($missing) { throw ("Missing MediaSession drawables in APK - " + ($missing -join ', ')) }
Write-Output "Verified $($required.Count) Android media drawables."
