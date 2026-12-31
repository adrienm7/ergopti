# tools/test/windows_scripts/lib/ollama_launcher_functions.ps1

# ==============================================================================
# MODULE: The Functions of the Ollama Launcher, Nothing Started
# DESCRIPTION:
# Loads ollama-runtime-launch.ps1 as another script would, which starts nothing, so
# that a case can call one of its checks alone. Dot-sourced after world.ps1.
# ==============================================================================

$Mandatory = @{}
foreach ($Name in 'ManagedHelperPath', 'ManagedHelperSha256', 'ManagedRoot', 'RootIdentity', 'PublishedPath', 'StageIdentity', 'TicketId', 'ManifestSha256', 'RuntimeTicket', 'ServeEnvironmentPath', 'ServeEnvironmentSha256', 'VendorDirectory', 'VendorSha256',
	'ProxyPolicyPath', 'ProxyPolicySha256', 'UpdaterDefaultsPath', 'UpdaterDefaultsSha256', 'RouteOriginsPath', 'RouteOriginsSha256', 'ProxyRelayContractPath', 'ProxyRelayContractSha256') { $Mandatory[$Name] = 'x' }
foreach ($Name in 'Port', 'StartedTick', 'DeadlineMs', 'ProxyRelayDialMs', 'ProxyRelayHandshakeMs', 'ProxyRelayIdleMs', 'ProxyRelayProbeMs', 'ProxyListProbeMs') { $Mandatory[$Name] = 1 }
Set-StrictMode -Off
. (Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama-runtime-launch.ps1') @Mandatory
