$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../hood server/HOOD_Server_Firewall.ps1')

function Assert($Value, [string]$Message) { if (-not $Value) { throw $Message } }
function Assert-Throws([scriptblock]$Action) {
    $thrown = $false
    try { & $Action | Out-Null } catch { $thrown = $true }
    Assert $thrown 'Expected an error.'
}
$dir = Join-Path ([IO.Path]::GetTempPath()) ('hood-firewall-test-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $dir | Out-Null
try {
    $config = Join-Path $dir 'hood_server.cfg'
    Assert ($null -eq (Get-HoodConfiguredPort $config)) 'Missing config must not guess.'
    Set-Content -LiteralPath $config -Value "[server]`nport=27015`n[directory]`nport=3000`n"
    Assert ((Get-HoodConfiguredPort $config) -eq 27015) 'Must read server section only.'
    Set-Content -LiteralPath $config -Value "[server]`nport = 12345 ; note`n[server]`nport=43210`n"
    Assert ((Get-HoodConfiguredPort $config) -eq 43210) 'Use last server port.'
    Set-Content -LiteralPath $config -Value "[server]`nport=0`n"
    Assert ($null -eq (Get-HoodConfiguredPort $config)) 'Invalid config must not guess.'
    foreach ($bad in @('', '0', '65536', '-2', '1; whoami', '1&whoami', '1.2', '999999999')) {
        Assert-Throws { ConvertTo-HoodPort $bad }
    }
    Assert ((ConvertTo-HoodPort ' 65535 ') -eq 65535) 'Valid max port.'

    # Simulate the Windows Firewall command boundary without changing the host firewall.
    $script:fakeRule = $null
    $script:fakeFilter = $null
    $script:createdCount = 0
    $script:denyNew = $false
    function Get-NetFirewallRule {
        [CmdletBinding()] param([string]$PolicyStore, [string]$Name)
        Assert ($PolicyStore -eq 'PersistentStore' -and $Name -eq 'HOOD-Server-UDP-27015') 'Wrong rule queried.'
        if ($null -ne $script:fakeRule) { return $script:fakeRule }
    }
    function Get-NetFirewallPortFilter {
        [CmdletBinding()] param([Parameter(ValueFromPipeline=$true)]$InputObject)
        process { return $script:fakeFilter }
    }
    function New-NetFirewallRule {
        [CmdletBinding()] param($PolicyStore, $Name, $DisplayName, $Direction, $Action, $Protocol, $LocalPort, $Profile, $Enabled)
        if ($script:denyNew) { throw 'Access denied' }
        Assert ($PolicyStore -eq 'PersistentStore' -and $Name -eq 'HOOD-Server-UDP-27015') 'Wrong rule identity.'
        Assert ($Direction -eq 'Inbound' -and $Action -eq 'Allow' -and $Protocol -eq 'UDP') 'Rule must allow inbound UDP only.'
        Assert ($LocalPort -eq 27015 -and $Profile -eq 'Any' -and $Enabled -eq 'True') 'Wrong port or profile.'
        $script:createdCount++
        $script:fakeRule = [pscustomobject]@{Direction=$Direction; Action=$Action; Enabled=$Enabled; Profile=$Profile}
        $script:fakeFilter = [pscustomobject]@{Protocol=$Protocol; LocalPort=$LocalPort}
        return $script:fakeRule
    }
    Assert ((Enable-HoodServerPort 27015) -eq 'created') 'Rule should be created.'
    Assert ((Enable-HoodServerPort 27015) -eq 'existing' -and $script:createdCount -eq 1) 'Rule must be idempotent.'
    $script:fakeFilter.Protocol = 'TCP'
    Assert-Throws { Enable-HoodServerPort 27015 }
    Assert ($script:createdCount -eq 1) 'Conflicting rule must not be changed.'
    $script:fakeFilter.Protocol = 'UDP'
    $script:fakeRule.Enabled = 'False'
    Assert-Throws { Enable-HoodServerPort 27015 }
    Assert-Throws { Enable-HoodServerPort 0 }
    $script:fakeRule = $null
    $script:denyNew = $true
    Assert-Throws { Enable-HoodServerPort 27015 }
    Assert ($script:createdCount -eq 1) 'A failed write must not be reported as success.'
    Write-Output 'PASS: firewall port selection, inbound UDP rule, idempotency and conflict handling'
} finally {
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
}
