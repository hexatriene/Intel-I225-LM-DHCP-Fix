# Install-EthernetFixTask.ps1
# Creates a scheduled task to run the Ethernet fix script every 5 minutes
# Must be run as Administrator

$TaskName = "EthernetAutoFix"
$ScriptPath = "C:\Users\micro\FixEthernet.ps1"

# Check if running as admin
$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")
if (-not $isAdmin) {
    Write-Host "ERROR: This script must be run as Administrator" -ForegroundColor Red
    Write-Host "Right-click PowerShell and select 'Run as Administrator'" -ForegroundColor Yellow
    exit 1
}

# Remove existing task if present
$existingTask = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($existingTask) {
    Write-Host "Removing existing task '$TaskName'..."
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
}

Write-Host "Creating scheduled task '$TaskName'..."

# Create the action - run PowerShell with the script
$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$ScriptPath`""

# Create trigger - every 5 minutes, indefinitely
# Note: Using 9999 days as "indefinite" since [TimeSpan]::MaxValue exceeds Task Scheduler limits
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 9999)

# Create principal - run as SYSTEM with highest privileges (needed to restart adapter)
$principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest

# Create settings
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -RunOnlyIfNetworkAvailable:$false -ExecutionTimeLimit (New-TimeSpan -Minutes 5)

# Register the task
$task = Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description "Automatically detects APIPA addresses on Ethernet and restarts the adapter to fix DHCP issues"

if ($task) {
    Write-Host "`nScheduled task '$TaskName' created successfully!" -ForegroundColor Green
    Write-Host "`nTask details:"
    Write-Host "  - Runs every 5 minutes"
    Write-Host "  - Runs as SYSTEM with highest privileges"
    Write-Host "  - Checks for APIPA (169.254.x.x) addresses"
    Write-Host "  - Automatically restarts Ethernet adapter if needed"
    Write-Host "  - Log file: C:\Users\micro\EthernetFix.log"
    Write-Host "`nTo disable: Unregister-ScheduledTask -TaskName '$TaskName' -Confirm:`$false"
    Write-Host "To run now: Start-ScheduledTask -TaskName '$TaskName'"
} else {
    Write-Host "ERROR: Failed to create scheduled task" -ForegroundColor Red
}
