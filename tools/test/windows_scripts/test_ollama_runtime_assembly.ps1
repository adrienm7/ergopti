# tools/test/windows_scripts/test_ollama_runtime_assembly.ps1

# ==============================================================================
# MODULE: The Eyes of the Ollama Launcher Are Loaded Once
# DESCRIPTION:
# The built file through which ollama-runtime-launch.ps1 sees its job and its clock:
# loaded from the folder it is told, not without one, and not a second time.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles @'
using System.Collections.Generic;
namespace Reflection {
	public static class Assembly {
		public static List<string> Asked = new List<string>();
		public static string Built;
		public static System.Reflection.Assembly LoadFrom(string file) { Asked.Add(file); return System.Reflection.Assembly.LoadFrom(Built); }
	}
}
'@
. (Join-Path $PSScriptRoot 'lib/ollama_launcher_functions.ps1')
$Loader = 'Reflection.Assembly' -as [type]
$Loader::Built = "$($World.Root)/eyes.dll"
Add-Type -OutputAssembly $Loader::Built -TypeDefinition 'namespace Ergopti.Ollama { public static class RuntimeObservation { } }'

Test-Case 'the built file is loaded from the folder of the launcher, once' {
	Assert-Refused { Initialize-OllamaRuntimeObservation '' } 'The runtime observation assembly needs the launcher directory.'
	Assert-Equal @($Loader::Asked) @()
	Initialize-OllamaRuntimeObservation '/app'
	Assert-Equal @($Loader::Asked) @('/app/ergopti_ollama_runtime_observation.dll')
	foreach ($Folder in '/app', '') { Initialize-OllamaRuntimeObservation $Folder }
	Assert-Equal $Loader::Asked.Count 1 'a session that has it needs no folder'
}

Complete-Test
