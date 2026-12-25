# checkov-strict.ps1 — Checkov Terraform strict scan (hard-fail on CRITICAL + HIGH)
# Stage: pre-push | Severity: CRITICAL + HIGH hard-fail; a missing severity counts as HIGH, as in CI
param([Parameter(ValueFromRemainingArguments)]$ExtraArgs)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\lib\common.ps1"

Invoke-PushSnapshot -HookPath $PSCommandPath -HookArguments $ExtraArgs

# Verify tool availability
$scanner = Test-ToolAvailable 'checkov'
if (-not $scanner) { exit 0 }

Start-ScanTimer

# Detect scan directories
$scanDirs = Get-ChangedDirs
if (-not $scanDirs -or $scanDirs.Count -eq 0) {
    Write-HookLog "PASS: No Terraform files selected"
    exit 0
}
$fileCount = Get-TfFileCount -Directories $scanDirs
Write-HookLog "Scanning... ($fileCount files in $($scanDirs.Count) directories)"

$overallExit = 0
$totalCritical = 0
$totalHigh = 0
$totalMedium = 0
$totalLow = 0

$policyFile = New-PassiveCheckovPolicy -ExtraArgs $ExtraArgs
try {
    foreach ($dir in $scanDirs) {
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }

        # The threshold is applied below, not with --hard-fail-on: Checkov gives its built-in
        # checks no severity without a platform API key, and that flag exits 0 for those.
        $checkovArgs = @('-d', $dir, '--framework', 'terraform', '--output', 'json', '--compact', '--quiet')

        # Run Checkov
        $output = & $scanner @checkovArgs --config-file $policyFile 2>&1
        $exitCode = $LASTEXITCODE

        if ($exitCode -eq 1) {
            # Only a report whose findings are all MEDIUM or LOW passes. A report that cannot
            # be read, or that lists no findings, blocks.
            $belowThreshold = $false
            # Parse findings
            try {
                $outputText = $output -join "`n"
                $json = $outputText | ConvertFrom-Json
                $failedChecks = $json.results.failed_checks
                if ($failedChecks) {
                    $counts = Get-ScannerSeverityCounts -Findings @($failedChecks) -Tool checkov
                    $totalCritical += $counts.CRITICAL
                    $totalHigh += $counts.HIGH
                    $totalMedium += $counts.MEDIUM
                    $totalLow += $counts.LOW
                    $belowThreshold = ($counts.CRITICAL + $counts.HIGH) -eq 0
                }
            } catch {
                $totalCritical += 1
            }
            # Show actionable details so developers know what to fix
            Show-CheckovFindings -JsonOutput ($output -join "`n")
            if (-not $belowThreshold) { $overallExit = 1 }
        } elseif ($exitCode -ne 0) {
            # Any exit but 0 or 1 is a tool error, including crashes and missing codes: blocks unless SCAN_ALLOW_TOOL_ERRORS=1
            $null = Get-HookExitCode -ToolExitCode $exitCode
        }
    }
} finally {
    Remove-Item -LiteralPath $policyFile -Force
}

$durationMs = Stop-ScanTimer

if ($overallExit -eq 0) {
    Write-HookLog "PASS: No findings above threshold"
    Write-ScanJson (Build-PassJson -Tool 'checkov' -DurationMs $durationMs)
} else {
    Write-HookLog "FAIL: $(Format-FindingSummary -Critical $totalCritical -High $totalHigh -Medium $totalMedium -Low $totalLow)"
    Write-ScanJson (Build-FindingsJson -Tool 'checkov' -DurationMs $durationMs -Critical $totalCritical -High $totalHigh -Medium $totalMedium -Low $totalLow)
}

exit $overallExit
