# tools/test/windows_scripts/test_network_relay_hop.ps1

# ==============================================================================
# MODULE: The Hop Is Loaded When a Relay Needs It
# DESCRIPTION:
# ergopti_network_routes.ps1 in a session that never had its loopback hop: the
# built file is loaded for the first relay that needs one, and only then.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
Add-Doubles @'
using System.Collections.Generic;
public static class ErgoptiWindowsProxyConfig { }
public static class ErgoptiNativeProxyEx { }
public static class ErgoptiNetworkPac { }
namespace Reflection {
	public static class Assembly {
		public static List<string> Asked = new List<string>();
		public static string Built;
		public static System.Reflection.Assembly LoadFrom(string file) { Asked.Add(file); return System.Reflection.Assembly.LoadFrom(Built); }
	}
}
'@
$Loader = 'Reflection.Assembly' -as [type]
$Loader::Built = "$($World.Root)/hop.dll"
Add-Type -OutputAssembly $Loader::Built -TypeDefinition 'public class ErgoptiRelayHop { public int Port; string door; public ErgoptiRelayHop(string scheme, string host, int port, string user, string password, int limit) { door = scheme; } public void Start() { Port = 4000 + door.Length; } }'
$Vendor = Get-RepoPath 'ergoptia.windows' 'vendor'
Set-StrictMode -Off
. (Join-Path $Vendor 'ergopti_network_routes.ps1')
$Rules = Get-ErgoptiNetworkPolicy (Get-RepoPath 'ergoptia.shared' 'core', 'network', 'data', 'proxy_policy.json')

Test-Case 'the hop is loaded once, for a relay that needs it' {
	Assert-Equal (Resolve-ErgoptiRelayEndpoint 'http://p:1' $Rules) 'http://p:1/'
	Assert-Equal @($Loader::Asked) @() 'a plain relay needs none'
	foreach ($Relay in 'socks5://p:1', 'https://p:1') { Assert-Equal (Resolve-ErgoptiRelayEndpoint $Relay $Rules) "http://127.0.0.1:$(4000 + $Relay.IndexOf(':'))/" $Relay }
	Assert-Equal @($Loader::Asked) @("$Vendor/ergopti_relay_hop.dll")
}

Complete-Test
