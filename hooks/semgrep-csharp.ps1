# semgrep-csharp.ps1 — Semgrep SAST for C# (p/csharp ruleset)
# Stage: pre-commit | Mode: scan ONLY staged .cs files | native Windows, no WSL
param([Parameter(ValueFromRemainingArguments)]$ExtraArgs)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\common.ps1"

Invoke-StagedSnapshot -HookPath $PSCommandPath -HookArguments $ExtraArgs

$scanner = Test-ToolAvailable 'semgrep'
if (-not $scanner) { exit 0 }

# Native Windows path (Fall-2025) + UTF-8 so Semgrep runs without WSL.
$env:PYTHONUTF8 = '1'
$env:SEMGREP_SEND_METRICS = 'off'

$files = Get-SemgrepStagedFiles -Language csharp -Extensions @('cs')
if (@($files).Count -eq 0) {
    if ($script:SemgrepExcluded -gt 0) {
        Write-HookLog "SKIPPED: every staged C# file is excluded; nothing was scanned"
        exit 0
    }
    Write-HookLog "PASS: No C# files staged"
    exit 0
}

$ruleset = if ($env:SEMGREP_RULESET_CSHARP) { $env:SEMGREP_RULESET_CSHARP } else { 'p/csharp' }

Start-ScanTimer
Write-HookLog "Scanning... ($(@($files).Count) C# files, $ruleset)"

# Single --json run -> accurate per-severity counts (parsed natively).
$tmpJson = New-TemporaryFile
$semgrepArgs = @('scan', '--config', $ruleset, '--metrics', 'off', '--json', '--output', $tmpJson)
if ($ExtraArgs) { $semgrepArgs += $ExtraArgs }
$semgrepArgs += '--'
$semgrepArgs += $files

& $scanner @semgrepArgs *> $null
$sgExit = $LASTEXITCODE
$durationMs = Stop-ScanTimer

try {
    if ($sgExit -notin @(0, 1)) {
        $null = Get-HookExitCode -ToolExitCode $sgExit
        Write-HookLog "SKIPPED: scanner error allowed by SCAN_ALLOW_TOOL_ERRORS=1; this is not a clean scan"
        Write-ScanJson (Build-PassJson -Tool 'semgrep-csharp' -DurationMs $durationMs)
        exit 0
    }
    $counts = Get-SemgrepCounts -JsonPath $tmpJson
    if ($sgExit -ne 0 -and $counts.Total -eq 0) {
        throw "Semgrep exited $sgExit with no finding; scan incomplete"
    }
    if ($counts.Total -eq 0) {
        Write-HookLog "PASS: No findings (${durationMs}ms)$(Get-SemgrepScanNote $counts.Warnings)"
        Write-ScanJson (Build-PassJson -Tool 'semgrep-csharp' -DurationMs $durationMs)
        exit 0
    } else {
        Show-SemgrepFindings -JsonPath $tmpJson
        Write-HookLog "FAIL: $(Format-FindingSummary -High $counts.High -Medium $counts.Medium -Low $counts.Low)"
        Write-ScanJson (Build-FindingsJson -Tool 'semgrep-csharp' -DurationMs $durationMs -High $counts.High -Medium $counts.Medium -Low $counts.Low)
        exit 1
    }
} finally {
    Remove-Item $tmpJson -ErrorAction SilentlyContinue
}
