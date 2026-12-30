# tools/test/windows_scripts/lib/ollama_launch.ps1

# ==============================================================================
# MODULE: A Start of the Ollama Server
# DESCRIPTION:
# A published version ready to start, with what ollama-runtime-launch.ps1 is given
# by the driver, stand-ins for the scripts of the proxy, and the start itself.
# Dot-sourced after ollama_runtime.ps1.
# ==============================================================================

$Runtime = 'fedcba9876543210fedcba9876543210'
$ReceiptFile = "$ManagedFolder\.runtime-$Runtime.json"
$Names = 'ergopti_route_plan.ps1', 'ergopti_network_routes.ps1', 'ergopti_windows_proxy_config.ps1', 'ergopti_native_proxy_ex.ps1', 'ergopti_network_pac.ps1'

<#
.SYNOPSIS
A published version, the settings of its server, and a child that listens at the second look.
#>
function New-Launch {
	New-Scene
	$World.Receipt = New-Version
	$World.Helper = Copy-Script 'ollama_managed_files.ps1'
	Write-WindowsFile 'C:\app\serve.json' '{"schema_version":1,"serve_environment":{"OLLAMA_NO_CLOUD":"1"}}'
	Write-WindowsFile 'C:\app\policy.json' '{}'; Write-WindowsFile 'C:\app\defaults.json' '{ }'
	Write-WindowsFile 'C:\app\origins.json' '{"route_lookup_budget_seconds":3,"clients":{"ollama":["https://registry.example/","https://files.example/"]}}'
	Write-WindowsFile 'C:\app\contract.json' '{"contract":1}'
	Write-WindowsFile 'C:\app\relay.exe' 'relay'
	foreach ($Name in $Names) { Write-WindowsFile "C:\app\vendor\$Name" '' }
	Write-WindowsFile 'C:\app\vendor\ergopti_route_plan.ps1' '. $World.Plan'
	Write-WindowsFile 'C:\app\vendor\ergopti_network_routes.ps1' '. $World.Lookup'
	$World.Lookup = { function Resolve-ErgoptiNativeNetworkRoutes($Origin, $Left, $Config, $Environment, $Policy, $Defaults) { "$Origin $($Left -gt 0 -and $Left -le 3000) [$Config] [$Environment] $Policy $Defaults" } }
	$World.Owned = @{ Ok = $true; Mode = 'direct'; Proxy = ''; Environment = [ordered]@{ NO_PROXY = '127.0.0.1' } }
	$World.Tunnel = 'open'; $World.Reply = @{ Status = 'required'; Scheme = 'ntlm' }; $World.Upstream = 'relay.example:8080'; $World.Asked = [Collections.Generic.List[string]]::new()
	$World.Plan = {
		function Get-ErgoptiOwnedProxyEnvironment($Origins, $Resolve, $ReadEnvironment, $Probe) {
			$World.Asked.Add("origins $($Origins -join ' ')"); $World.Asked.Add((& $Resolve 'https://asked/')); $World.Asked.Add("read $(& $ReadEnvironment 'PROBE_ME')"); $World.Asked.Add((& $Probe 'http://p/'))
			return $World.Owned
		}
		function Test-ErgoptiRelayReachable($Relay, $TimeoutMs) { "reach $Relay $TimeoutMs" }
		function Test-ErgoptiRelayTunnel($Relay, $Target, $TimeoutMs) { $World.Asked.Add("tunnel $Relay $Target $TimeoutMs"); return $World.Tunnel }
		function New-ErgoptiRelayUpstream($Proxy) { $World.Asked.Add("upstream $Proxy"); return $World.Upstream }
		function New-ErgoptiRelayProbeArguments($Upstream, $Authority, $DialMs, $HandshakeMs) { "probe $Upstream $Authority $DialMs $HandshakeMs" }
		function New-ErgoptiRelayRunPrefix($Upstream, $Variable, $DialMs, $HandshakeMs, $IdleMs) { "run $Upstream $Variable $DialMs $HandshakeMs $IdleMs" }
		function Read-ErgoptiRelayProbe($Code, $Output, $Contract) { $World.Asked.Add("reply $Code $Output $($Contract.contract)"); return $World.Reply }
	}
	$World.Child = New-Program 7 "$($World.Published.version_path)\ollama.exe"
	$World.Child.ExitCode = 5
	$World.Port = { if ($World.Glances -gt 2) { & $Listen 7 } }
	$World.Start = $null
	[Scene]::Starts = { param($Start) if ($Start.FileName -ceq 'C:\app\relay.exe' -and $Start.Arguments -match '^probe') { $Made = New-Program 5; $Made.StandardOutput.Text = 'said'; return $Made }; $World.Start = $Start; return $World.Child }
	$World.Signed = $null; $World.Abandons = $false
}

<#
.SYNOPSIS
Runs the launcher; gives its status and its words.
#>
function Invoke-Launch([hashtable]$Change = @{}) {
	[Spoken]::Clear()
	$Given = @{ ManagedHelperPath = 'C:\app\ollama_managed_files.ps1'; ManagedHelperSha256 = $World.Helper; ManagedRoot = $ManagedFolder; RootIdentity = $World.Receipt.root_identity; PublishedPath = $World.Published.version_path; StageIdentity = $World.Receipt.stage_identity; TicketId = $Ticket
		ManifestSha256 = $World.Receipt.manifest_sha256; RuntimeTicket = $Runtime; Port = 11434; StartedTick = 900; DeadlineMs = 60000; ServeEnvironmentPath = 'C:\app\serve.json'; ServeEnvironmentSha256 = Get-FileDigest 'C:\app\serve.json'; VendorDirectory = 'C:\app\vendor'
		VendorSha256 = Get-Digest ([System.Text.Encoding]::UTF8.GetBytes((@($Names | ForEach-Object { "$_`n$(Get-FileDigest "C:\app\vendor\$_")`n" }) -join ''))); ProxyPolicyPath = 'C:\app\policy.json'; ProxyPolicySha256 = Get-FileDigest 'C:\app\policy.json'
		UpdaterDefaultsPath = 'C:\app\defaults.json'; UpdaterDefaultsSha256 = Get-FileDigest 'C:\app\defaults.json'; RouteOriginsPath = 'C:\app\origins.json'; RouteOriginsSha256 = Get-FileDigest 'C:\app\origins.json'; ProxyRelayContractPath = 'C:\app\contract.json'; ProxyRelayContractSha256 = Get-FileDigest 'C:\app\contract.json'
		ProxyRelayDialMs = 11; ProxyRelayHandshakeMs = 12; ProxyRelayIdleMs = 13; ProxyRelayProbeMs = 14; ProxyListProbeMs = 15 }
	foreach ($Key in $Change.Keys) { $Given[$Key] = $Change[$Key] }
	$ErrorActionPreference = 'Continue'; Set-StrictMode -Off
	$global:Error.Clear()
	$Printed = & $Launcher @Given
	$Code = $LASTEXITCODE
	# The program says only the type of a refusal: a case that fails shows the words.
	$World.Why = @($global:Error | ForEach-Object { "$($_.Exception.Message) $($_.ScriptStackTrace)" })[0]
	if ($World.Abandons) { [Drive]::Held.Clear() }
	Assert-Equal @($Printed, @([Drive]::Held), [Scene]::Open.Count) @($null, @(), 0) 'what it prints, and what stays open'
	return @{ code = $Code; said = [Spoken]::Error().Trim() }
}
$Refused = 'Owned Ollama runtime refused: System.Management.Automation.RuntimeException'
$Relays = @{ ProxyRelayPath = 'C:\app\relay.exe'; ProxyRelaySha256 = Get-Digest ([System.Text.Encoding]::UTF8.GetBytes('relay')) }

<#
.SYNOPSIS
The receipt the launcher signed, read when its server ended.
#>
function Read-Signed { return [System.IO.File]::ReadAllText([Drive]::At($ReceiptFile)) | ConvertFrom-Json }
