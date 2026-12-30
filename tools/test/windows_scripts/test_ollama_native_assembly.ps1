# tools/test/windows_scripts/test_ollama_native_assembly.ps1

# ==============================================================================
# MODULE: The Native Half of the Ollama Files
# DESCRIPTION:
# ollama_managed_files.ps1 loads the assembly beside it once, with the one that
# reads archives, and only on Windows.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles @'
namespace Reflection { public static class Assembly { public static string Told = ""; public static object LoadFrom(string path) { Told += path + ";"; return null; } public static object Load(string name) { Told += name + ";"; return null; } } }
public static class Loads { public static System.PlatformID Platform = System.PlatformID.Win32NT; public static string Take() { var told = Reflection.Assembly.Told; Reflection.Assembly.Told = ""; return told; } }
public class Version1 { public System.PlatformID Platform { get { return Loads.Platform; } } }
public static class Environment { public static Version1 OSVersion { get { return new Version1(); } } }
'@
$Folder = Get-RepoPath 'ai.package' 'src', 'windows', 'engine', 'ollama'
. "$Folder/ollama_managed_files.ps1"

Test-Case 'the assemblies are loaded once, on Windows' {
	[Loads]::Platform = 'Unix'
	Assert-Refused { Initialize-OllamaManagedNative } 'Managed Ollama files require native Windows.'
	[Loads]::Platform = 'Win32NT'
	Assert-Equal @((Initialize-OllamaManagedNative), [Loads]::Take()) @($null, "$Folder/ergopti_ollama_managed_native.dll;System.IO.Compression, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089;")
	Add-Doubles 'namespace Ergopti.Ollama { public static class ManagedNative { } }'
	Assert-Equal @((Initialize-OllamaManagedNative), [Loads]::Take()) @($null, '')
}

Complete-Test
