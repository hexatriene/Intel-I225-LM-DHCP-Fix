# FixEthernet.ps1 - Automatic Ethernet Adapter Recovery Script
# Detects APIPA (169.254.x.x) addresses and restarts the adapter to fix DHCP issues
# For Intel I225-LM adapter on HexSkullNUC
#
# Statistics tracked:
#   - Total checks performed
#   - Failed network detections
#   - Fix attempts
#   - Successful fixes
#   - Failed fixes

param(
    [switch]$Force,      # Force restart even if IP looks OK
    [switch]$Verbose,    # Enable verbose logging
    [switch]$DryRun,     # Show what would happen without making changes
    [switch]$ShowStats   # Just show statistics and exit
)

$AdapterName = "Ethernet"
$LogFile = "C:\Users\micro\EthernetFix.log"
$StatsFile = "C:\Users\micro\EthernetFixStats.json"

# Initialize or load statistics
function Get-Stats {
    if (Test-Path $StatsFile) {
        try {
            return Get-Content $StatsFile -Raw | ConvertFrom-Json
        } catch {
            # Corrupted file, start fresh
        }
    }
    return [PSCustomObject]@{
        TotalChecks = 0
        FailedNetworkDetections = 0
        FixAttempts = 0
        SuccessfulFixes = 0
        FailedFixes = 0
        LastCheck = $null
        LastFailure = $null
        LastFixAttempt = $null
        LastSuccessfulFix = $null
        FailureHistory = @()
    }
}

function Save-Stats {
    param($Stats)
    $Stats | ConvertTo-Json -Depth 5 | Set-Content $StatsFile -Force
}

function Write-Log {
    param([string]$Message, [string]$Level = "INFO")
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logEntry = "[$timestamp] [$Level] $Message"

    # Rotate log if too large (> 1MB)
    if ((Test-Path $LogFile) -and ((Get-Item $LogFile).Length -gt 1MB)) {
        $backupLog = $LogFile -replace '\.log$', "_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
        Move-Item $LogFile $backupLog -Force
    }

    Add-Content -Path $LogFile -Value $logEntry -ErrorAction SilentlyContinue

    if ($Verbose -or $Level -in @("ERROR", "WARNING", "SUCCESS", "STATS")) {
        switch ($Level) {
            "ERROR"   { Write-Host $logEntry -ForegroundColor Red }
            "WARNING" { Write-Host $logEntry -ForegroundColor Yellow }
            "SUCCESS" { Write-Host $logEntry -ForegroundColor Green }
            "STATS"   { Write-Host $logEntry -ForegroundColor Cyan }
            default   { Write-Host $logEntry }
        }
    }
}

function Test-InternetConnectivity {
    param([int]$Retries = 2)

    for ($i = 0; $i -lt $Retries; $i++) {
        try {
            # Try multiple targets for reliability
            $targets = @("8.8.8.8", "1.1.1.1", "208.67.222.222")
            foreach ($target in $targets) {
                $ping = Test-Connection -ComputerName $target -Count 1 -Quiet -ErrorAction SilentlyContinue
                if ($ping) { return $true }
            }
        } catch {}
        if ($i -lt $Retries - 1) { Start-Sleep -Milliseconds 500 }
    }
    return $false
}

function Get-CurrentIPStatus {
    $adapter = Get-NetAdapter -Name $AdapterName -ErrorAction SilentlyContinue
    if (-not $adapter) {
        return @{ Status = "NotFound"; IP = $null; IsAPIPA = $false }
    }

    if ($adapter.Status -ne "Up") {
        return @{ Status = $adapter.Status; IP = $null; IsAPIPA = $false }
    }

    $ipConfig = Get-NetIPAddress -InterfaceAlias $AdapterName -AddressFamily IPv4 -ErrorAction SilentlyContinue
    if (-not $ipConfig) {
        return @{ Status = "NoIP"; IP = $null; IsAPIPA = $false }
    }

    $ip = $ipConfig.IPAddress
    $isAPIPA = $ip -like "169.254.*"

    return @{
        Status = $adapter.Status
        IP = $ip
        IsAPIPA = $isAPIPA
        LinkSpeed = $adapter.LinkSpeed
    }
}

function Restart-EthernetAdapter {
    param([bool]$DryRun = $false)

    if ($DryRun) {
        Write-Log "DRY RUN: Would disable and re-enable adapter '$AdapterName'" "WARNING"
        return "DryRun"
    }

    Write-Log "EXECUTING: Disabling adapter '$AdapterName'..."

    try {
        Disable-NetAdapter -Name $AdapterName -Confirm:$false -ErrorAction Stop
        Write-Log "EXECUTED: Adapter disabled, waiting 3 seconds..."
        Start-Sleep -Seconds 3

        Write-Log "EXECUTING: Re-enabling adapter '$AdapterName'..."
        Enable-NetAdapter -Name $AdapterName -Confirm:$false -ErrorAction Stop
        Write-Log "EXECUTED: Adapter re-enabled"

        # Wait for adapter to come up and get DHCP lease
        Write-Log "Waiting for DHCP lease (max 30 seconds)..."
        $maxWait = 30
        $waited = 0

        while ($waited -lt $maxWait) {
            Start-Sleep -Seconds 2
            $waited += 2

            $status = Get-CurrentIPStatus
            if ($status.IP -and -not $status.IsAPIPA) {
                Write-Log "IP obtained: $($status.IP) after $waited seconds"
                return "IPObtained"
            }
        }

        Write-Log "Timeout: No valid IP after $maxWait seconds" "WARNING"
        return "Timeout"

    } catch {
        Write-Log "EXCEPTION during adapter restart: $_" "ERROR"
        return "Error"
    }
}

# Show statistics and exit if requested
if ($ShowStats) {
    $stats = Get-Stats
    Write-Host "`n=== Ethernet Fix Statistics ===" -ForegroundColor Cyan
    Write-Host "Total checks performed:       $($stats.TotalChecks)"
    Write-Host "Failed network detections:    $($stats.FailedNetworkDetections)"
    Write-Host "Fix attempts:                 $($stats.FixAttempts)"
    Write-Host "Successful fixes:             $($stats.SuccessfulFixes)"
    Write-Host "Failed fixes:                 $($stats.FailedFixes)"
    Write-Host "`nLast check:          $($stats.LastCheck)"
    Write-Host "Last failure:        $($stats.LastFailure)"
    Write-Host "Last fix attempt:    $($stats.LastFixAttempt)"
    Write-Host "Last successful fix: $($stats.LastSuccessfulFix)"

    if ($stats.FailureHistory -and $stats.FailureHistory.Count -gt 0) {
        Write-Host "`n--- Recent Failure History (last 10) ---" -ForegroundColor Yellow
        $stats.FailureHistory | Select-Object -Last 10 | ForEach-Object {
            Write-Host "  $($_.Timestamp): $($_.Reason) -> $($_.Result)"
        }
    }
    exit 0
}

# Main execution
$stats = Get-Stats
$stats.TotalChecks++
$stats.LastCheck = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")

Write-Log "=== Ethernet Fix Check #$($stats.TotalChecks) Started ===" "INFO"

$status = Get-CurrentIPStatus
Write-Log "Current: Status=$($status.Status), IP=$($status.IP), APIPA=$($status.IsAPIPA), Link=$($status.LinkSpeed)"

$needsFix = $false
$reason = ""

if ($Force) {
    $needsFix = $true
    $reason = "Forced restart requested"
} elseif ($status.Status -eq "NotFound") {
    Write-Log "Adapter not found!" "ERROR"
    Save-Stats $stats
    exit 1
} elseif ($status.Status -ne "Up") {
    $needsFix = $true
    $reason = "Adapter status is '$($status.Status)'"
} elseif ($status.IsAPIPA) {
    $needsFix = $true
    $reason = "APIPA address detected ($($status.IP))"
} elseif (-not $status.IP) {
    $needsFix = $true
    $reason = "No IP address assigned"
} elseif (-not (Test-InternetConnectivity)) {
    $needsFix = $true
    $reason = "No internet connectivity (IP: $($status.IP))"
}

if ($needsFix) {
    # Record the failure detection
    $stats.FailedNetworkDetections++
    $stats.LastFailure = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    Write-Log "PROBLEM DETECTED (#$($stats.FailedNetworkDetections)): $reason" "WARNING"

    # Attempt the fix
    $stats.FixAttempts++
    $stats.LastFixAttempt = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    Write-Log "FIX ATTEMPT #$($stats.FixAttempts): Restarting adapter..." "WARNING"

    $restartResult = Restart-EthernetAdapter -DryRun:$DryRun

    # Create history entry
    $historyEntry = [PSCustomObject]@{
        Timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        Reason = $reason
        RestartResult = $restartResult
        Result = "Pending"
    }

    if ($DryRun) {
        $historyEntry.Result = "DryRun"
        Write-Log "DRY RUN complete - no actual changes made" "WARNING"
    } else {
        # Verify fix with fresh internet test
        Write-Log "VERIFYING: Testing internet connectivity after fix..."
        Start-Sleep -Seconds 2

        $postFixStatus = Get-CurrentIPStatus
        $postFixInternet = Test-InternetConnectivity -Retries 3

        if ($postFixInternet -and $postFixStatus.IP -and -not $postFixStatus.IsAPIPA) {
            $stats.SuccessfulFixes++
            $stats.LastSuccessfulFix = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            $historyEntry.Result = "SUCCESS"
            Write-Log "FIX SUCCESSFUL (#$($stats.SuccessfulFixes)): Internet restored, IP=$($postFixStatus.IP)" "SUCCESS"
        } else {
            $stats.FailedFixes++
            $historyEntry.Result = "FAILED"
            Write-Log "FIX FAILED (#$($stats.FailedFixes)): Internet=$postFixInternet, IP=$($postFixStatus.IP), APIPA=$($postFixStatus.IsAPIPA)" "ERROR"
        }
    }

    # Add to history (keep last 100 entries)
    if (-not $stats.FailureHistory) { $stats.FailureHistory = @() }
    $stats.FailureHistory = @($stats.FailureHistory) + $historyEntry
    if ($stats.FailureHistory.Count -gt 100) {
        $stats.FailureHistory = $stats.FailureHistory | Select-Object -Last 100
    }

} else {
    Write-Log "Network healthy: IP=$($status.IP), Internet=OK"
}

# Log current statistics summary
Write-Log "STATS: Checks=$($stats.TotalChecks), Failures=$($stats.FailedNetworkDetections), Attempts=$($stats.FixAttempts), Success=$($stats.SuccessfulFixes), Failed=$($stats.FailedFixes)" "STATS"

Save-Stats $stats
Write-Log "=== Ethernet Fix Check Completed ===" "INFO"
