# Intel I225-LM DHCP Auto-Fix

Automatic recovery script for Intel I225-LM Ethernet adapters that fail to obtain DHCP leases and fall back to APIPA (169.254.x.x) addresses.

## The Problem

The Intel I225-LM 2.5GbE controller has a known bug where it occasionally drops link and fails to obtain a DHCP lease (error 0x79), resulting in an autoconfigured APIPA address. This leaves the system without network connectivity until the adapter is manually restarted.

## The Solution

This PowerShell script runs as a scheduled task every 5 minutes and:

1. Checks if the Ethernet adapter has an APIPA address (169.254.x.x)
2. Verifies internet connectivity
3. Automatically disables and re-enables the adapter if issues are detected
4. Waits for a valid DHCP lease
5. Logs all activity and tracks statistics

## Files

| File | Description |
|------|-------------|
| `FixEthernet.ps1` | Main monitoring and recovery script |
| `Install-EthernetFixTask.ps1` | Creates the Windows scheduled task |

## Installation

1. Clone or download this repository to `C:\Users\<username>\`

2. Run the installer as Administrator:
   ```powershell
   powershell -ExecutionPolicy Bypass -File Install-EthernetFixTask.ps1
   ```

3. The scheduled task will:
   - Run every 5 minutes
   - Run as SYSTEM with highest privileges
   - Automatically restart the adapter when DHCP issues are detected

## Manual Usage

```powershell
# Run a check (requires admin for fixes)
.\FixEthernet.ps1

# Force restart even if IP looks OK
.\FixEthernet.ps1 -Force

# See what would happen without making changes
.\FixEthernet.ps1 -DryRun

# View statistics
.\FixEthernet.ps1 -ShowStats

# Enable verbose output
.\FixEthernet.ps1 -Verbose
```

## Logs and Statistics

- **Log file**: `EthernetFix.log` (auto-rotates at 1MB)
- **Statistics**: `EthernetFixStats.json`

Statistics tracked:
- Total checks performed
- Failed network detections
- Fix attempts
- Successful/failed fixes
- Failure history (last 100 events)

## Additional Mitigations

In addition to this script, the following driver/settings changes may help:

1. **Update the driver** - Intel has released updates addressing I225-LM stability
   - Original: 2.1.3.15
   - Updated: 2.1.5.7 (or newer)

2. **Enable "Idle power down restriction"** in adapter properties
   - Device Manager → Network Adapters → Intel I225-LM → Properties → Advanced
   - Set "Idle power down restriction" to Enabled

## Uninstalling

```powershell
Unregister-ScheduledTask -TaskName "EthernetAutoFix" -Confirm:$false
```

## License

MIT License - Feel free to use and modify as needed.
