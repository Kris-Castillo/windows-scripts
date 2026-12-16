<#
.SYNOPSIS
    Network Diagnostics Toolkit - a menu-driven network troubleshooting tool.

.DESCRIPTION
    QUICK AND COMMON
     1. Run all quick tests (gateway + internet + DNS, with a diagnosis)
     2. Check internet connectivity
     3. Check DNS resolution
     4. Identify default gateway
     5. Display IP configuration
     6. Test connection to another device
     7. Flush DNS cache                 (Administrator)
     8. Release and renew IP            (Administrator)

    MORE TOOLS
     9. Wi-Fi details
    10. Packet loss / latency test
    11. Traceroute
    12. Restart a network adapter       (Administrator)
    13. Proxy and hosts file check
    14. Public IP lookup
    15. Winsock and TCP/IP reset        (Administrator, reboot needed)

    REPORT
    16. Generate a diagnostic report (saved to your Desktop)

.NOTES
    Run in PowerShell:  .\Network-Diagnostics-Toolkit.ps1
    If scripts are blocked:  powershell -ExecutionPolicy Bypass -File .\Network-Diagnostics-Toolkit.ps1
    Or use Run-Network-Diagnostics-Toolkit.bat (it asks for admin rights for you).
#>

# ---------- Settings ----------
$script:PingTargets  = @('8.8.8.8', '1.1.1.1')          # Used for internet test
$script:DnsTestNames = @('www.google.com', 'www.microsoft.com', 'www.cloudflare.com')

# ---------- Helpers ----------
function Write-Header {
    param([string]$Title)
    Write-Host ""
    Write-Host ("=" * 60) -ForegroundColor Cyan
    Write-Host "  $Title" -ForegroundColor Cyan
    Write-Host ("=" * 60) -ForegroundColor Cyan
}

function Write-Pass { param([string]$Text) Write-Host "  [PASS] $Text" -ForegroundColor Green }
function Write-Fail { param([string]$Text) Write-Host "  [FAIL] $Text" -ForegroundColor Red }
function Write-Info { param([string]$Text) Write-Host "  [INFO] $Text" -ForegroundColor Yellow }

function Test-IsAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($id)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-DefaultGateway {
    $routes = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Where-Object { $_.NextHop -ne '0.0.0.0' } |
        Sort-Object { $_.RouteMetric + $_.InterfaceMetric }
    return $routes
}

function Pause-Menu {
    Write-Host ""
    Write-Host "  Complete." -ForegroundColor Green
    Write-Host ""
    Read-Host "  Press Enter to return to the menu" | Out-Null
}

function Confirm-AdminOrWarn {
    if (Test-IsAdmin) { return $true }
    Write-Fail "This option needs Administrator rights."
    Write-Info "Close this window and run the toolkit as Administrator"
    Write-Info "(or use Run-Network-Diagnostics-Toolkit.bat, which asks for it automatically)."
    return $false
}

# ---------- 1. Run all quick tests ----------
function Invoke-QuickCheck {
    Write-Header "1. Quick Check (gateway + internet + DNS)"

    $gw = Get-DefaultGateway | Select-Object -First 1
    $gatewayFound = [bool]$gw
    $gatewayPing = $false
    if ($gatewayFound) {
        $gatewayPing = [bool](Test-Connection -ComputerName $gw.NextHop -Count 2 -Quiet -ErrorAction SilentlyContinue)
    }

    $internetOk = $false
    foreach ($target in $script:PingTargets) {
        if (Test-Connection -ComputerName $target -Count 2 -Quiet -ErrorAction SilentlyContinue) {
            $internetOk = $true
            break
        }
    }

    $dnsOk = $false
    foreach ($name in $script:DnsTestNames) {
        try {
            Resolve-DnsName -Name $name -Type A -ErrorAction Stop | Out-Null
            $dnsOk = $true
            break
        } catch { }
    }

    Write-Host ""
    if ($gatewayFound) { Write-Pass "Default gateway found ($($gw.NextHop))" } else { Write-Fail "No default gateway found" }
    if ($gatewayPing)  { Write-Pass "Gateway responds to ping" }              else { Write-Fail "Gateway did not respond to ping" }
    if ($internetOk)   { Write-Pass "Internet reachable (by IP address)" }    else { Write-Fail "Internet NOT reachable (by IP address)" }
    if ($dnsOk)        { Write-Pass "DNS name resolution working" }           else { Write-Fail "DNS name resolution NOT working" }

    Write-Host ""
    Write-Host "  DIAGNOSIS" -ForegroundColor Cyan
    if (-not $gatewayFound) {
        Write-Info "No gateway means this device isn't properly connected to a network."
        Write-Info "Check the cable or Wi-Fi, then try option 8 (release and renew IP)."
    } elseif ($internetOk -and $dnsOk) {
        Write-Pass "Everything looks healthy."
        if (-not $gatewayPing) { Write-Info "(The router just doesn't answer ping, which is normal on some networks.)" }
    } elseif ($internetOk -and -not $dnsOk) {
        Write-Info "Internet works but names don't resolve: this is a DNS problem."
        Write-Info "Try option 7 (flush DNS), or check the DNS servers in option 5."
    } elseif ($gatewayPing -and -not $internetOk) {
        Write-Info "The local network is fine but nothing past the router is reachable."
        Write-Info "Likely the modem or ISP. Try restarting the modem/router."
    } else {
        Write-Info "Connectivity is failing at several points. Try option 8 (renew IP),"
        Write-Info "then option 12 (restart adapter), then option 15 (network reset)."
    }
}

# ---------- 2. Internet connectivity ----------
function Test-InternetConnectivity {
    Write-Header "2. Internet Connectivity"
    $anyUp = $false
    foreach ($target in $script:PingTargets) {
        Write-Info "Pinging $target ..."
        if (Test-Connection -ComputerName $target -Count 2 -Quiet -ErrorAction SilentlyContinue) {
            Write-Pass "$target is reachable"
            $anyUp = $true
        } else {
            Write-Fail "$target is NOT reachable"
        }
    }
    Write-Host ""
    if ($anyUp) {
        Write-Pass "Internet connection appears to be working."
    } else {
        Write-Fail "No internet connectivity detected."
        Write-Info "Next steps: check the cable/Wi-Fi, then try option 4 (gateway) and option 5 (IP config)."
    }
}

# ---------- 3. DNS resolution ----------
function Test-DnsResolution {
    Write-Header "3. DNS Resolution"
    $okCount = 0
    foreach ($name in $script:DnsTestNames) {
        try {
            $result = Resolve-DnsName -Name $name -Type A -ErrorAction Stop |
                Where-Object { $_.Type -eq 'A' } | Select-Object -First 1
            Write-Pass "$name -> $($result.IPAddress)"
            $okCount++
        } catch {
            Write-Fail "$name could not be resolved"
        }
    }
    Write-Host ""
    Write-Info "DNS servers in use:"
    Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.ServerAddresses } |
        ForEach-Object { Write-Host ("    {0,-25} {1}" -f $_.InterfaceAlias, ($_.ServerAddresses -join ', ')) }
    Write-Host ""
    if ($okCount -eq $script:DnsTestNames.Count) {
        Write-Pass "DNS is working."
    } elseif ($okCount -gt 0) {
        Write-Info "DNS is partially working ($okCount of $($script:DnsTestNames.Count))."
    } else {
        Write-Fail "DNS is not resolving. If option 2 passed, DNS is likely the problem (try option 7)."
    }
}

# ---------- 4. Default gateway ----------
function Show-DefaultGateway {
    Write-Header "4. Default Gateway"
    $gateways = Get-DefaultGateway
    if (-not $gateways) {
        Write-Fail "No default gateway found. The device may not be connected to a network."
        return
    }
    foreach ($gw in $gateways) {
        $alias = (Get-NetAdapter -InterfaceIndex $gw.InterfaceIndex -ErrorAction SilentlyContinue).Name
        Write-Host ("  Gateway : {0}" -f $gw.NextHop) -ForegroundColor White
        Write-Host ("  Adapter : {0}" -f $alias)
        if (Test-Connection -ComputerName $gw.NextHop -Count 2 -Quiet -ErrorAction SilentlyContinue) {
            Write-Pass "Gateway $($gw.NextHop) responds to ping"
        } else {
            Write-Fail "Gateway $($gw.NextHop) did not respond (it may block ping, or be down)"
        }
        Write-Host ""
    }
}

# ---------- 5. IP configuration ----------
function Show-IpConfiguration {
    Write-Header "5. IP Configuration"
    ipconfig /all | Out-Host
}

# ---------- 6. Test connection to another device ----------
function Test-OtherDevice {
    Write-Header "6. Test Connection to Another Device"
    $target = Read-Host "  Enter hostname or IP address"
    if ([string]::IsNullOrWhiteSpace($target)) {
        Write-Fail "No target entered."
        return
    }
    $target = $target.Trim()

    Write-Info "Pinging $target (4 packets) ..."
    Write-Host ""
    ping.exe -n 4 $target | Out-Host

    $port = Read-Host "  Optionally test a TCP port (e.g. 80, 443, 3389) or press Enter to skip"
    if ($port -match '^\d+$') {
        Write-Info "Testing TCP port $port on $target ..."
        try {
            $tnc = Test-NetConnection -ComputerName $target -Port ([int]$port) -WarningAction SilentlyContinue
            if ($tnc.TcpTestSucceeded) {
                Write-Pass "Port $port is open on $target"
            } else {
                Write-Fail "Port $port is closed or blocked on $target"
            }
        } catch {
            Write-Fail "Port test failed: $($_.Exception.Message)"
        }
    }
}

# ---------- 7. Flush DNS ----------
function Clear-DnsCacheTool {
    Write-Header "7. Flush DNS Cache"
    if (-not (Test-IsAdmin)) {
        Write-Info "Not running as Administrator. Flushing may fail."
        Write-Info "Tip: right-click PowerShell > Run as administrator, then run this script again."
    }
    try {
        Clear-DnsClientCache -ErrorAction Stop
        Write-Pass "DNS cache flushed successfully."
    } catch {
        Write-Info "Clear-DnsClientCache failed, trying ipconfig /flushdns ..."
        $out = ipconfig /flushdns 2>&1
        $out | Out-Host
        if ($LASTEXITCODE -eq 0) {
            Write-Pass "DNS cache flushed successfully."
        } else {
            Write-Fail "Could not flush DNS cache. Run this script as Administrator."
        }
    }
}

# ---------- 8. Release and renew IP ----------
function Reset-IpLease {
    Write-Header "8. Release and Renew IP"
    if (-not (Confirm-AdminOrWarn)) { return }
    Write-Info "This briefly drops your network connection while a new IP address is requested."
    $confirm = Read-Host "  Continue? (y/n)"
    if ($confirm -ne 'y') {
        Write-Info "Cancelled."
        return
    }
    Write-Info "Releasing current IP address ..."
    ipconfig /release | Out-Host
    Write-Info "Requesting a new IP address ..."
    ipconfig /renew | Out-Host
    Write-Host ""
    Write-Info "New IPv4 addresses:"
    Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
        ForEach-Object { Write-Host ("    {0,-25} {1}" -f $_.InterfaceAlias, $_.IPAddress) }
    Write-Host ""
    Write-Info "If you only see 169.254.x.x addresses (or none), the device could not reach a DHCP server."
}

# ---------- 9. Wi-Fi details ----------
function Show-WifiDetails {
    Write-Header "9. Wi-Fi Details"
    $out = netsh wlan show interfaces 2>&1
    if ($LASTEXITCODE -ne 0 -or ($out -join ' ') -match 'not running|no wireless interface') {
        Write-Fail "No Wi-Fi adapter found, or the WLAN service isn't running."
        Write-Info "(This is normal on a desktop that uses a network cable.)"
        return
    }
    $out | Out-Host
    $signal = ($out | Select-String -Pattern '^\s*Signal\s*:\s*(\d+)%' | Select-Object -First 1)
    if ($signal) {
        $pct = [int]$signal.Matches[0].Groups[1].Value
        Write-Host ""
        if ($pct -ge 70)     { Write-Pass "Signal strength is good ($pct%)." }
        elseif ($pct -ge 40) { Write-Info "Signal strength is fair ($pct%). Moving closer to the router may help." }
        else                 { Write-Fail "Signal strength is weak ($pct%). Expect drops and slow speeds." }
    }
}

# ---------- 10. Packet loss / latency test ----------
function Test-PacketLoss {
    Write-Header "10. Packet Loss / Latency Test"
    $target = Read-Host "  Host to test (press Enter for 8.8.8.8)"
    if ([string]::IsNullOrWhiteSpace($target)) { $target = '8.8.8.8' }
    $target = $target.Trim()

    $countInput = Read-Host "  Number of pings, 1-200 (press Enter for 20)"
    $count = 20
    if ($countInput -match '^\d+$' -and [int]$countInput -ge 1 -and [int]$countInput -le 200) {
        $count = [int]$countInput
    }

    Write-Info "Sending $count pings to $target ..."
    Write-Host ""
    $ping = New-Object System.Net.NetworkInformation.Ping
    $times = New-Object System.Collections.Generic.List[int]
    for ($i = 1; $i -le $count; $i++) {
        $ok = $false
        try {
            $reply = $ping.Send($target, 2000)
            if ($reply.Status -eq 'Success') {
                $ok = $true
                $times.Add([int]$reply.RoundtripTime)
                Write-Host ("    {0,3}/{1}  reply in {2} ms" -f $i, $count, $reply.RoundtripTime) -ForegroundColor Green
            } else {
                Write-Host ("    {0,3}/{1}  {2}" -f $i, $count, $reply.Status) -ForegroundColor Red
            }
        } catch {
            Write-Host ("    {0,3}/{1}  could not reach host" -f $i, $count) -ForegroundColor Red
        }
        Start-Sleep -Milliseconds 300
    }

    $received = $times.Count
    $lost = $count - $received
    $lossPct = [math]::Round(($lost / $count) * 100, 1)

    Write-Host ""
    Write-Host "  RESULTS" -ForegroundColor Cyan
    Write-Host ("    Sent: {0}   Received: {1}   Lost: {2} ({3}%)" -f $count, $received, $lost, $lossPct)
    if ($received -gt 0) {
        $stats = $times | Measure-Object -Minimum -Maximum -Average
        Write-Host ("    Latency: min {0} ms   avg {1} ms   max {2} ms" -f $stats.Minimum, [math]::Round($stats.Average, 1), $stats.Maximum)
    }
    Write-Host ""
    if ($lossPct -eq 0)    { Write-Pass "No packet loss. Connection to $target is stable." }
    elseif ($lossPct -le 5) { Write-Info "Minor packet loss. May cause occasional lag or stutter." }
    else                   { Write-Fail "Significant packet loss. The connection is unstable." }
}

# ---------- 11. Traceroute ----------
function Invoke-Traceroute {
    Write-Header "11. Traceroute"
    $target = Read-Host "  Host to trace (press Enter for 8.8.8.8)"
    if ([string]::IsNullOrWhiteSpace($target)) { $target = '8.8.8.8' }
    $target = $target.Trim()
    Write-Info "Tracing route to $target (up to 30 hops, this can take a minute) ..."
    Write-Host ""
    tracert.exe -d -h 30 $target | Out-Host
    Write-Host ""
    Write-Info "Where the hops start showing 'Request timed out' (and never recover) is usually where the problem is."
}

# ---------- 12. Restart a network adapter ----------
function Restart-NetworkAdapterTool {
    Write-Header "12. Restart a Network Adapter"
    if (-not (Confirm-AdminOrWarn)) { return }

    $adapters = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue)
    if ($adapters.Count -eq 0) { $adapters = @(Get-NetAdapter -ErrorAction SilentlyContinue) }
    if ($adapters.Count -eq 0) {
        Write-Fail "No network adapters found."
        return
    }

    for ($i = 0; $i -lt $adapters.Count; $i++) {
        Write-Host ("   {0}. {1,-28} {2}" -f ($i + 1), $adapters[$i].Name, $adapters[$i].Status)
    }
    Write-Host ""
    $sel = Read-Host "  Enter the number of the adapter to restart (or press Enter to cancel)"
    if ($sel -notmatch '^\d+$' -or [int]$sel -lt 1 -or [int]$sel -gt $adapters.Count) {
        Write-Info "Cancelled."
        return
    }

    $name = $adapters[[int]$sel - 1].Name
    Write-Info "Restarting '$name' (your connection will drop for a few seconds) ..."
    try {
        Restart-NetAdapter -Name $name -ErrorAction Stop
        Start-Sleep -Seconds 5
        $status = (Get-NetAdapter -Name $name -ErrorAction SilentlyContinue).Status
        Write-Pass "Adapter '$name' restarted. Current status: $status"
    } catch {
        Write-Fail "Could not restart the adapter: $($_.Exception.Message)"
    }
}

# ---------- 13. Proxy and hosts file check ----------
function Get-ProxyHostsLines {
    $lines = New-Object System.Collections.Generic.List[string]

    $lines.Add("Windows proxy settings (current user):")
    $reg = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if ($reg) {
        $enabled = if ($reg.ProxyEnable -eq 1) { 'ON' } else { 'off' }
        $lines.Add("  Manual proxy : $enabled")
        if ($reg.ProxyServer)   { $lines.Add("  Proxy server : $($reg.ProxyServer)") }
        if ($reg.AutoConfigURL) { $lines.Add("  Auto-config script: $($reg.AutoConfigURL)") }
    } else {
        $lines.Add("  Could not read proxy settings.")
    }

    $lines.Add("")
    $lines.Add("System (WinHTTP) proxy:")
    (netsh winhttp show proxy 2>&1) | Where-Object { $_.Trim() } | ForEach-Object { $lines.Add("  $($_.Trim())") }

    $lines.Add("")
    $hostsPath = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    $lines.Add("Custom entries in the hosts file ($hostsPath):")
    try {
        $entries = @(Get-Content -Path $hostsPath -ErrorAction Stop | Where-Object { $_ -match '^\s*[^#\s]' })
        if ($entries.Count -eq 0) {
            $lines.Add("  None (the hosts file is clean).")
        } else {
            $entries | ForEach-Object { $lines.Add("  $($_.Trim())") }
        }
    } catch {
        $lines.Add("  Could not read the hosts file.")
    }
    return $lines.ToArray()
}

function Show-ProxyHostsCheck {
    Write-Header "13. Proxy and Hosts File Check"
    $lines = Get-ProxyHostsLines
    $lines | ForEach-Object { Write-Host "  $_" }
    Write-Host ""
    $text = $lines -join "`n"
    if ($text -match 'Manual proxy : ON' -or $text -match 'Auto-config script') {
        Write-Info "A proxy is configured. If the internet is failing, a stale or wrong proxy could be the cause."
    }
    if ($text -notmatch 'hosts file is clean' -and $text -match 'Custom entries') {
        Write-Info "Custom hosts entries can redirect websites. Make sure you recognize each one."
    }
}

# ---------- 14. Public IP lookup ----------
function Show-PublicIp {
    Write-Header "14. Public IP Lookup"
    Write-Info "This contacts an outside service (ipify.org) to see what address the internet sees."
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
    $services = @('https://api.ipify.org', 'https://ifconfig.me/ip')
    foreach ($svc in $services) {
        try {
            $ip = (Invoke-RestMethod -Uri $svc -TimeoutSec 8 -ErrorAction Stop).ToString().Trim()
            if ($ip) {
                Write-Pass "Your public IP address is: $ip"
                return
            }
        } catch { }
    }
    Write-Fail "Could not look up the public IP. The internet may be down or the services blocked."
}

# ---------- 15. Winsock and TCP/IP reset ----------
function Reset-NetworkStack {
    Write-Header "15. Winsock and TCP/IP Reset"
    if (-not (Confirm-AdminOrWarn)) { return }
    Write-Info "This resets the Windows network stack to defaults. It fixes corrupted network"
    Write-Info "settings but also clears custom static IP / DNS settings on some setups."
    Write-Info "A restart is required afterward."
    $confirm = Read-Host "  Continue? (y/n)"
    if ($confirm -ne 'y') {
        Write-Info "Cancelled."
        return
    }
    Write-Info "Resetting Winsock ..."
    netsh winsock reset | Out-Host
    Write-Info "Resetting TCP/IP ..."
    netsh int ip reset | Out-Host
    Write-Host ""
    Write-Pass "Reset commands finished."
    Write-Info "Please RESTART your computer for the changes to take effect."
}

# ---------- 16. Diagnostic report ----------
function New-DiagnosticReport {
    Write-Header "16. Generate Diagnostic Report"
    $desktop = [Environment]::GetFolderPath('Desktop')
    $stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
    $path = Join-Path $desktop "Network-Diagnostic-Report_$stamp.txt"

    Write-Info "Collecting data, this takes a few seconds ..."
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("NETWORK DIAGNOSTIC REPORT")
    $lines.Add("Generated : $(Get-Date)")
    $lines.Add("Computer  : $env:COMPUTERNAME")
    $lines.Add("User      : $env:USERNAME")
    $lines.Add("Admin     : $(Test-IsAdmin)")
    $lines.Add("")

    # Connectivity
    $lines.Add("---- INTERNET CONNECTIVITY ----")
    foreach ($target in $script:PingTargets) {
        $ok = Test-Connection -ComputerName $target -Count 2 -Quiet -ErrorAction SilentlyContinue
        $lines.Add(("{0,-20} {1}" -f $target, $(if ($ok) { 'PASS' } else { 'FAIL' })))
    }
    $lines.Add("")

    # DNS
    $lines.Add("---- DNS RESOLUTION ----")
    foreach ($name in $script:DnsTestNames) {
        try {
            $r = Resolve-DnsName -Name $name -Type A -ErrorAction Stop |
                Where-Object { $_.Type -eq 'A' } | Select-Object -First 1
            $lines.Add(("{0,-25} PASS  {1}" -f $name, $r.IPAddress))
        } catch {
            $lines.Add(("{0,-25} FAIL" -f $name))
        }
    }
    $lines.Add("")

    # Gateway
    $lines.Add("---- DEFAULT GATEWAY ----")
    $gateways = Get-DefaultGateway
    if ($gateways) {
        foreach ($gw in $gateways) {
            $ok = Test-Connection -ComputerName $gw.NextHop -Count 2 -Quiet -ErrorAction SilentlyContinue
            $lines.Add(("{0,-20} ping: {1}" -f $gw.NextHop, $(if ($ok) { 'PASS' } else { 'FAIL' })))
        }
    } else {
        $lines.Add("No default gateway found.")
    }
    $lines.Add("")

    # IP config
    $lines.Add("---- IP CONFIGURATION ----")
    (ipconfig /all) | ForEach-Object { $lines.Add($_) }
    $lines.Add("")

    # Adapters
    $lines.Add("---- NETWORK ADAPTERS ----")
    Get-NetAdapter -ErrorAction SilentlyContinue | ForEach-Object {
        $lines.Add(("{0,-25} {1,-12} {2}" -f $_.Name, $_.Status, $_.LinkSpeed))
    }
    $lines.Add("")

    # Wi-Fi
    $lines.Add("---- WI-FI ----")
    $wifi = netsh wlan show interfaces 2>&1
    if ($LASTEXITCODE -eq 0 -and -not (($wifi -join ' ') -match 'not running|no wireless interface')) {
        $wifi | ForEach-Object { $lines.Add($_) }
    } else {
        $lines.Add("No Wi-Fi adapter found.")
    }
    $lines.Add("")

    # Proxy and hosts
    $lines.Add("---- PROXY AND HOSTS FILE ----")
    Get-ProxyHostsLines | ForEach-Object { $lines.Add($_) }
    $lines.Add("")
    $lines.Add("---- END OF REPORT ----")

    try {
        $lines | Out-File -FilePath $path -Encoding UTF8 -ErrorAction Stop
        Write-Pass "Report saved to:"
        Write-Host "    $path" -ForegroundColor White
    } catch {
        Write-Fail "Could not save report: $($_.Exception.Message)"
    }
}

# ---------- Big DONE banner ----------
function Show-DoneBanner {
    $banner = @'

   ____   ___  _   _ _____
  |  _ \ / _ \| \ | | ____|
  | | | | | | |  \| |  _|
  | |_| | |_| | |\  | |___
  |____/ \___/|_| \_|_____|

'@
    Write-Host $banner -ForegroundColor Green
    Write-Host "  Network Diagnostics Toolkit - Complete" -ForegroundColor Green
    Write-Host ""
    Write-Host "  ------------------------------------------------------------" -ForegroundColor Yellow
    Write-Host "  REMINDER: If you turned OFF Smart App Control to run this," -ForegroundColor Yellow
    Write-Host "  please turn it back ON when you're done:" -ForegroundColor Yellow
    Write-Host "  Windows Security > App & browser control >" -ForegroundColor Yellow
    Write-Host "  Smart App Control settings > On" -ForegroundColor Yellow
    Write-Host "  ------------------------------------------------------------" -ForegroundColor Yellow
    Write-Host ""
}

# ---------- Menu ----------
function Write-MenuItem {
    param([int]$Number, [string]$Text)
    Write-Host ("  {0,2}. {1}" -f $Number, $Text)
}

function Show-Menu {
    Clear-Host
    $adminText = if (Test-IsAdmin) { 'Yes' } else { 'No' }
    Write-Host ""
    Write-Host "  ==========================================" -ForegroundColor Cyan
    Write-Host "         NETWORK DIAGNOSTICS TOOLKIT" -ForegroundColor Cyan
    Write-Host "  ==========================================" -ForegroundColor Cyan
    Write-Host "   Running as Administrator: $adminText" -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "   QUICK AND COMMON" -ForegroundColor Yellow
    Write-MenuItem 1  "Run all quick tests"
    Write-MenuItem 2  "Check internet connectivity"
    Write-MenuItem 3  "Check DNS resolution"
    Write-MenuItem 4  "Identify default gateway"
    Write-MenuItem 5  "Display IP configuration"
    Write-MenuItem 6  "Test connection to another device"
    Write-MenuItem 7  "Flush DNS cache (admin)"
    Write-MenuItem 8  "Release and renew IP (admin)"
    Write-Host ""
    Write-Host "   MORE TOOLS" -ForegroundColor Yellow
    Write-MenuItem 9  "Wi-Fi details"
    Write-MenuItem 10 "Packet loss / latency test"
    Write-MenuItem 11 "Traceroute"
    Write-MenuItem 12 "Restart a network adapter (admin)"
    Write-MenuItem 13 "Proxy and hosts file check"
    Write-MenuItem 14 "Public IP lookup"
    Write-MenuItem 15 "Winsock and TCP/IP reset (admin)"
    Write-Host ""
    Write-Host "   REPORT" -ForegroundColor Yellow
    Write-MenuItem 16 "Generate a diagnostic report"
    Write-Host ""
    Write-MenuItem 0  "Exit"
    Write-Host "  ==========================================" -ForegroundColor Cyan
    Write-Host "   Tip: If you turned off Smart App Control to run" -ForegroundColor DarkYellow
    Write-Host "   this tool, remember to turn it back on after." -ForegroundColor DarkYellow
}

do {
    Show-Menu
    $choice = Read-Host "  Select an option (0-16)"
    switch ($choice) {
        '1'  { Invoke-QuickCheck;            Pause-Menu }
        '2'  { Test-InternetConnectivity;    Pause-Menu }
        '3'  { Test-DnsResolution;           Pause-Menu }
        '4'  { Show-DefaultGateway;          Pause-Menu }
        '5'  { Show-IpConfiguration;         Pause-Menu }
        '6'  { Test-OtherDevice;             Pause-Menu }
        '7'  { Clear-DnsCacheTool;           Pause-Menu }
        '8'  { Reset-IpLease;                Pause-Menu }
        '9'  { Show-WifiDetails;             Pause-Menu }
        '10' { Test-PacketLoss;              Pause-Menu }
        '11' { Invoke-Traceroute;            Pause-Menu }
        '12' { Restart-NetworkAdapterTool;   Pause-Menu }
        '13' { Show-ProxyHostsCheck;         Pause-Menu }
        '14' { Show-PublicIp;                Pause-Menu }
        '15' { Reset-NetworkStack;           Pause-Menu }
        '16' { New-DiagnosticReport;         Pause-Menu }
        '0'  { }
        default {
            Write-Host "  Invalid choice. Please enter a number from 0 to 16." -ForegroundColor Red
            Start-Sleep -Seconds 1
        }
    }
} while ($choice -ne '0')

Clear-Host
Show-DoneBanner
