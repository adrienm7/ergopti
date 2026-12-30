# tools/test/windows_scripts/test_ollama_observation.ps1

# ==============================================================================
# MODULE: The Native Half of the Ollama Launcher
# DESCRIPTION:
# ollama-runtime-launch.ps1 loads the assembly that watches its job from the
# folder it is told, once, and says so when it is told none.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles 'namespace Reflection { public static class Assembly { public static string Told = ""; public static object LoadFrom(string path) { Told += path + ";"; return null; } } } public static class Loads { public static string Take() { var told = Reflection.Assembly.Told; Reflection.Assembly.Told = ""; return told; } }'
$Text = 'x'; $Number = 1
$Mandatory = @{ ManagedHelperPath = $Text; ManagedHelperSha256 = $Text; ManagedRoot = $Text; RootIdentity = $Text; PublishedPath = $Text; StageIdentity = $Text; TicketId = $Text; ManifestSha256 = $Text; RuntimeTicket = $Text; Port = $Number; StartedTick = $Number; DeadlineMs = $Number
	ServeEnvironmentPath = $Text; ServeEnvironmentSha256 = $Text; VendorDirectory = $Text; VendorSha256 = $Text; ProxyPolicyPath = $Text; ProxyPolicySha256 = $Text; UpdaterDefaultsPath = $Text; UpdaterDefaultsSha256 = $Text; RouteOriginsPath = $Text; RouteOriginsSha256 = $Text
	ProxyRelayContractPath = $Text; ProxyRelayContractSha256 = $Text; ProxyRelayDialMs = $Number; ProxyRelayHandshakeMs = $Number; ProxyRelayIdleMs = $Number; ProxyRelayProbeMs = $Number; ProxyListProbeMs = $Number }
. (Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama', 'ollama-runtime-launch.ps1') @Mandatory

Test-Case 'the assembly is loaded once, from the folder of the launcher' {
	Assert-Refused { Initialize-OllamaRuntimeObservation '' } 'The runtime observation assembly needs the launcher directory.'
	Assert-Equal ([Loads]::Take()) ''
	Initialize-OllamaRuntimeObservation '/launcher'
	Assert-Equal ([Loads]::Take()) '/launcher/ergopti_ollama_runtime_observation.dll;'
	Add-Doubles 'namespace Ergopti.Ollama { public static class RuntimeObservation { } }'
	Initialize-OllamaRuntimeObservation ''
	Assert-Equal ([Loads]::Take()) ''
}

Complete-Test
