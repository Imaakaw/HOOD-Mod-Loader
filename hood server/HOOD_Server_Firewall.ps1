# Opens only the configured game's inbound UDP port in Windows Defender Firewall.
# Dot-sourcing exposes the functions for tests; the interactive entry point runs only via -File.

function ConvertTo-HoodPort([string]$Text) {
    $value = 0
    $textPort = $Text.Trim()
    if ($textPort -notmatch '^[0-9]{1,5}$' -or
        -not [int]::TryParse($textPort, [ref]$value) -or $value -lt 1 -or $value -gt 65535) {
        throw 'El puerto debe ser un numero entre 1 y 65535.'
    }
    return $value
}

function Get-HoodConfiguredPort([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $inServer = $false
    $portText = $null
    foreach ($line in (Get-Content -LiteralPath $Path -ErrorAction Stop)) {
        $line = $line.Trim()
        if ($line -match '^\[([^\]]+)\]\s*(?:[;#].*)?$') {
            $inServer = $Matches[1] -ieq 'server'
        } elseif ($inServer -and $line -match '^port\s*=\s*(.*)$') {
            $portText = ($Matches[1] -split '[;#]', 2)[0].Trim()
        }
    }
    if ($null -eq $portText) { return $null }
    try { return ConvertTo-HoodPort $portText } catch { return $null }
}

function Test-HoodFirewallRule($Rule, [int]$Port) {
    if ($null -eq $Rule -or @($Rule).Count -ne 1) { return $false }
    if ([string]$Rule.Direction -ne 'Inbound' -or [string]$Rule.Action -ne 'Allow' -or
        [string]$Rule.Enabled -ne 'True' -or [string]$Rule.Profile -ne 'Any') { return $false }
    $filter = @($Rule | Get-NetFirewallPortFilter -ErrorAction Stop)
    if ($filter.Count -ne 1) { return $false }
    return ([string]$filter[0].Protocol -in @('UDP', '17') -and [string]$filter[0].LocalPort -eq [string]$Port)
}

function Enable-HoodServerPort([int]$Port) {
    if ($Port -lt 1 -or $Port -gt 65535) { throw 'Puerto invalido.' }
    $ruleName = "HOOD-Server-UDP-$Port"
    $existing = @(Get-NetFirewallRule -PolicyStore PersistentStore -Name $ruleName -ErrorAction SilentlyContinue)
    if ($existing.Count -gt 0) {
        if (-not (Test-HoodFirewallRule $existing[0] $Port)) {
            throw "La regla $ruleName ya existe pero no coincide. Revisala en Firewall de Windows."
        }
        return 'existing'
    }
    $null = New-NetFirewallRule -PolicyStore PersistentStore -Name $ruleName `
        -DisplayName "HOOD Server UDP $Port" -Direction Inbound -Action Allow `
        -Protocol UDP -LocalPort $Port -Profile Any -Enabled True -ErrorAction Stop
    $created = @(Get-NetFirewallRule -PolicyStore PersistentStore -Name $ruleName -ErrorAction Stop)
    if ($created.Count -ne 1 -or -not (Test-HoodFirewallRule $created[0] $Port)) {
        throw "No se pudo verificar la regla $ruleName. Revisala en Firewall de Windows."
    }
    return 'created'
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
            throw 'Ejecuta HOOD_Server_Firewall.bat como administrador.'
        }
        $configPath = Join-Path $PSScriptRoot 'hood_server.cfg'
        $configuredPort = Get-HoodConfiguredPort $configPath
        if ($null -ne $configuredPort) {
            $answer = Read-Host "Puerto UDP en hood_server.cfg: $configuredPort. Pulsa Enter para usarlo o escribe otro"
            if ([string]::IsNullOrWhiteSpace($answer)) { $answer = [string]$configuredPort }
        } else {
            Write-Host 'No se encontro un puerto valido en hood_server.cfg. El puerto habitual es 27015.'
            $answer = Read-Host 'Escribe el puerto UDP configurado para este servidor'
        }
        $port = ConvertTo-HoodPort $answer
        $result = Enable-HoodServerPort $port
        if ($result -eq 'existing') { Write-Host "La regla UDP $port ya estaba activa." }
        else { Write-Host "Regla de entrada UDP $port creada en el firewall de Windows." }
        Write-Host 'Comprueba tambien las reglas de red del proveedor de la VPS y NAT, si corresponde.'
        Write-Host 'El panel de administracion sigue limitado a esta computadora.'
        exit 0
    } catch {
        Write-Host ("No se pudo abrir el puerto: " + $_.Exception.Message)
        exit 1
    }
}
