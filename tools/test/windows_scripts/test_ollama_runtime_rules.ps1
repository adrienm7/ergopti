# tools/test/windows_scripts/test_ollama_runtime_rules.ps1

# ==============================================================================
# MODULE: What the Ollama Launcher Trusts
# DESCRIPTION:
# Each check of ollama-runtime-launch.ps1 alone: the captured code and settings,
# the relay that signs in to a proxy, the program it starts, the port that must be
# its own, and the wait for the last program it started.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_runtime.ps1')

$Text = 'x'
$Number = 1
$Mandatory = @{ ManagedHelperPath = $Text; ManagedHelperSha256 = $Text; ManagedRoot = $Text; RootIdentity = $Text; PublishedPath = $Text; StageIdentity = $Text; TicketId = $Text; ManifestSha256 = $Text; RuntimeTicket = $Text; Port = $Number; StartedTick = $Number; DeadlineMs = $Number
	ServeEnvironmentPath = $Text; ServeEnvironmentSha256 = $Text; VendorDirectory = $Text; VendorSha256 = $Text; ProxyPolicyPath = $Text; ProxyPolicySha256 = $Text; UpdaterDefaultsPath = $Text; UpdaterDefaultsSha256 = $Text; RouteOriginsPath = $Text; RouteOriginsSha256 = $Text
	ProxyRelayContractPath = $Text; ProxyRelayContractSha256 = $Text; ProxyRelayDialMs = $Number; ProxyRelayHandshakeMs = $Number; ProxyRelayIdleMs = $Number; ProxyRelayProbeMs = $Number; ProxyListProbeMs = $Number }
Set-StrictMode -Off
. $Launcher @Mandatory
$Digest = { param($Path) Get-Digest ([System.IO.File]::ReadAllBytes([Drive]::At($Path))) }

Test-Case 'code and settings are read only when they are the captured ones' {
	New-Scene
	Write-WindowsFile 'C:\app\a.ps1' "'ran'"
	Write-WindowsFile 'C:\app\a.json' '{"a":1}'
	$Code = & $Digest 'C:\app\a.ps1'
	$Json = & $Digest 'C:\app\a.json'
	$Read = Read-OllamaRuntimeSource 'C:\app\a.ps1' $Code
	Assert-Equal @((& $Read.block), $Read.block.File, $Read.stream.CanRead) @('ran', 'C:\app\a.ps1', $true)
	$Read.stream.Dispose()
	Assert-Equal (Read-OllamaRuntimeJson 'C:\app\a.json' $Json).a 1
	$Image = Open-OllamaRelayImage 'C:\app\a.ps1' $Code
	Assert-Equal $Image.CanRead $true 'the relay stays held'
	$Image.Dispose()
	foreach ($Case in @({ param($Path, $Hash) Read-OllamaRuntimeSource $Path $Hash }, 'Runtime code requires its captured absolute source and digest.', 'The captured managed runtime helper changed.', $Code, 'C:\app\a.ps1'),
		@({ param($Path, $Hash) Read-OllamaRuntimeJson $Path $Hash }, 'A runtime declaration requires its captured absolute source and digest.', 'A captured runtime declaration changed.', $Json, 'C:\app\a.json'),
		@({ param($Path, $Hash) Open-OllamaRelayImage $Path $Hash }, 'The relay requires its captured absolute path and digest.', 'The captured relay changed.', $Code, 'C:\app\a.ps1'),
		@({ param($Path, $Hash) Read-OllamaServeEnvironment $Path $Hash }, 'The serve environment requires its captured absolute source and digest.', 'The captured serve environment changed.', $Json, 'C:\app\a.json')) {
		foreach ($Wrong in @('app\a', $Case[3]), @('/app/a', $Case[3]), @($Case[4], 'x'), @($Case[4], "$($Case[3])`n"), @($Case[4], $Case[3].ToUpperInvariant())) { Assert-Closed { & $Case[0] $Wrong[0] $Wrong[1] } $Case[1] }
		Assert-Closed { & $Case[0] $Case[4] ('0' * 64) } $Case[2]
	}
	foreach ($Row in @('a.ps1', { param($Path, $Hash) Read-OllamaRuntimeSource $Path $Hash }), @('b.json', { param($Path, $Hash) Read-OllamaRuntimeJson $Path $Hash }), @('c.json', { param($Path, $Hash) Read-OllamaServeEnvironment $Path $Hash })) {
		$World.Path = "C:\app\$($Row[0])"
		Write-WindowsFile $World.Path $(if ($Row[0] -eq 'a.ps1') { "'?'" } else { '{"schema_version":1,"serve_environment":{"A":"?"}}' })
		$Bytes = [System.IO.File]::ReadAllBytes([Drive]::At($World.Path)); $Bytes[[Array]::IndexOf($Bytes, [byte]63)] = 0xff
		[System.IO.File]::WriteAllBytes([Drive]::At($World.Path), $Bytes)
		$Said = 'read'; try { [void](& $Row[1] $World.Path (& $Digest $World.Path)) } catch { $Said = $_.Exception.Message }
		Assert-Equal ($Said -match 'Unable to translate bytes \[FF\]') $true "a letter that is not UTF-8 in $($Row[0]): $Said"
		Assert-Equal @([Drive]::Held) @()
	}
	[System.IO.File]::WriteAllBytes([Drive]::At('C:\app\a.ps1'), [byte[]](0xef, 0xbb, 0xbf, 39, 120, 39))
	$Read = Read-OllamaRuntimeSource 'C:\app\a.ps1' (& $Digest 'C:\app\a.ps1'); $Read.stream.Dispose()
	Assert-Equal ([int]$Read.block.Ast.Extent.Text[0]) 0xfeff 'the code is the captured one to its first letter: a mark is not taken off'
	Write-WindowsFile 'C:\app\bad.ps1' 'if ('
	Assert-Closed { Read-OllamaRuntimeSource 'C:\app\bad.ps1' (& $Digest 'C:\app\bad.ps1') } 'The captured managed runtime helper cannot be parsed.'
}

<#
.SYNOPSIS
Reads the settings of the server from this text.
#>
function Read-Settings([string]$Json) {
	Write-WindowsFile 'C:\app\serve.json' $Json
	return Read-OllamaServeEnvironment 'C:\app\serve.json' (& $Digest 'C:\app\serve.json')
}

Test-Case 'the settings of the server are plain variables, never its address or its models' {
	New-Scene
	Assert-Equal (Read-Settings '{"schema_version":1,"serve_environment":{"OLLAMA_NO_CLOUD":"1","A2_B":""}}') ([ordered]@{ OLLAMA_NO_CLOUD = '1'; A2_B = '' })
	$Wrong = 'The serve environment declaration is invalid.'
	foreach ($Json in '{"schema_version":2,"serve_environment":{"A":"1"}}', '{"schema_version":"1","serve_environment":{"A":"1"}}', '{"schema_version":1,"serve_environment":[]}', '{"schema_version":1}', '{"schema_version":1,"serve_environment":{"A":"1"},"more":1}', '{"schema_version":1,"other":{"A":"1"}}', '{"other":1,"serve_environment":{"A":"1"}}',
		'{"schema_version":1,"serve_environment":{"OLLAMA_HOST":"1"}}', '{"schema_version":1,"serve_environment":{"OLLAMA_MODELS":"1"}}', '{"schema_version":1,"serve_environment":{"a":"1"}}', '{"schema_version":1,"serve_environment":{"2A":"1"}}', '{"schema_version":1,"serve_environment":{"A-B":"1"}}', '{"schema_version":1,"serve_environment":{"A":1}}', '{"schema_version":1,"serve_environment":{"A":"1\n"}}', '{"schema_version":1,"serve_environment":{"A":"1\r"}}', '{"schema_version":1,"serve_environment":{"A":"1\u0000"}}') {
		Assert-Refused { Read-Settings $Json } $Wrong
	}
	Assert-Refused { Read-Settings '{"schema_version":1,"serve_environment":{}}' } 'The serve environment declaration is empty.'
	Assert-Refused { Read-Settings '' } 'The serve environment size is invalid.'
	Assert-Refused { Read-Settings '1' } $Wrong
	$Full = '{"schema_version":1,"serve_environment":{"A":"1"}}'
	Assert-Equal (Read-Settings $Full.PadRight(65536)).Count 1
	Assert-Refused { Read-Settings $Full.PadRight(65537) } 'The serve environment size is invalid.'
}

Test-Case 'the scripts of the proxy are taken as one list, or not at all' {
	New-Scene
	$Names = Get-OllamaRuntimeVendorNames
	Assert-Equal $Names @('ergopti_route_plan.ps1', 'ergopti_network_routes.ps1', 'ergopti_windows_proxy_config.ps1', 'ergopti_native_proxy_ex.ps1', 'ergopti_network_pac.ps1')
	foreach ($Name in $Names) { Write-WindowsFile "C:\vendor\$Name" "'$Name'" }
	$All = { Get-Digest ([System.Text.Encoding]::UTF8.GetBytes((@($Names | ForEach-Object { "$_`n$(& $Digest "C:\vendor\$_")`n" }) -join ''))) }
	$Captured = & $All
	$Sources = Open-OllamaRuntimeVendor 'C:\vendor' $Captured
	Assert-Equal @(@($Sources.Keys), (& $Sources['ergopti_network_pac.ps1'].block), $Sources['ergopti_network_pac.ps1'].block.File, @([Drive]::Held).Count) @($Names, 'ergopti_network_pac.ps1', 'C:\vendor\ergopti_network_pac.ps1', 5)
	foreach ($Source in $Sources.Values) { $Source.stream.Dispose() }
	foreach ($Wrong in @('vendor', $Captured), @('C:\vendor', 'x'), @('C:\vendor', "$Captured`n")) { Assert-Closed { Open-OllamaRuntimeVendor $Wrong[0] $Wrong[1] } 'The runtime proxy dependencies require their captured directory and digest.' }
	[System.IO.File]::WriteAllBytes([Drive]::At('C:\vendor\ergopti_network_pac.ps1'), [byte[]](39, 0xff, 39))
	$Said = 'read'; try { [void](Open-OllamaRuntimeVendor 'C:\vendor' (& $All)) } catch { $Said = $_.Exception.Message }
	Assert-Equal @(($Said -match 'Unable to translate bytes \[FF\]'), @([Drive]::Held)) @($true, @()) $Said
	[System.IO.File]::WriteAllBytes([Drive]::At('C:\vendor\ergopti_network_pac.ps1'), [byte[]](0xef, 0xbb, 0xbf, 39, 120, 39))
	$Sources = Open-OllamaRuntimeVendor 'C:\vendor' (& $All); foreach ($Source in $Sources.Values) { $Source.stream.Dispose() }
	Assert-Equal ([int]$Sources['ergopti_network_pac.ps1'].block.Ast.Extent.Text[0]) 0xfeff 'nor here'
	Write-WindowsFile 'C:\vendor\ergopti_network_pac.ps1' "'other'"
	Assert-Closed { Open-OllamaRuntimeVendor 'C:\vendor' $Captured } 'The runtime proxy dependency inventory changed.'
	Write-WindowsFile 'C:\vendor\ergopti_network_pac.ps1' 'if ('
	Assert-Closed { Open-OllamaRuntimeVendor 'C:\vendor' (& $All) } 'A runtime proxy dependency cannot be parsed.'
}

Test-Case 'the server is started for this machine alone, with its own models' {
	$Start = New-OllamaRuntimeStart 'C:\o\ollama.exe' 11434 'C:\m' ([ordered]@{ OLLAMA_NO_CLOUD = '1' })
	Assert-Equal @($Start.FileName, $Start.Arguments, $Start.UseShellExecute) @('C:\o\ollama.exe', 'serve', $false)
	$Given = $Start.EnvironmentVariables
	Assert-Equal @($Given['OLLAMA_HOST'], $Given['OLLAMA_MODELS'], $Given['OLLAMA_NO_CLOUD'], $Given['KEPT'], $Given.ContainsKey('ERGOPTI_PROXY_OVERRIDE')) @('127.0.0.1:11434', 'C:\m', '1', 'yes', $false)
	foreach ($Wrong in $null, @{ A = '1' }, ([ordered]@{})) { Assert-Refused { New-OllamaRuntimeStart 'x' 1 'y' $Wrong } 'The managed server requires its shared serve environment.' }
}

Test-Case 'the time left counts from the original request' {
	[Scene]::Now = 1500
	Assert-Equal (Get-OllamaRuntimeRemaining @{ started_tick = 1000; deadline_ms = 501 }) 1
	Assert-Equal (Get-OllamaRuntimeRemaining @{ started_tick = 1500; deadline_ms = 9 }) 9
	foreach ($Request in @{ started_tick = 1000; deadline_ms = 500 }, @{ started_tick = 1501; deadline_ms = 500 }) { Assert-Refused { Get-OllamaRuntimeRemaining $Request } 'The original runtime readiness deadline expired.' }
}

Test-Case 'a request that misses a part is refused by its name' {
	[Scene]::Now = 1500
	$Said = ''; try { [void](Get-OllamaRuntimeRemaining @{ started_tick = 1000 }) } catch { $Said = $_.Exception.Message }
	Assert-Equal ($Said -match 'deadline_ms') $true $Said
}

Test-Case 'only the program that was started may hold the port' {
	New-Scene
	$Child = New-Program 7
	$World.Port = { & $Listen 7; & $Listen 9 '127.0.0.1' 80 }
	Assert-OllamaOwnedListener $Child 11434
	Assert-Equal @(Get-OllamaRuntimeListeners 80).Count 1
	$No = 'The loopback listener is not the exact foreground runtime.'
	foreach ($Port in { }, { & $Listen 8 }, { & $Listen 7 '0.0.0.0' }, { & $Listen 7; & $Listen 7 '::1' }) { $World.Port = $Port; Assert-Refused { Assert-OllamaOwnedListener $Child 11434 } $No }
	$World.Port = { & $Listen 7 }
	$Child.Lives = 0
	Assert-Refused { Assert-OllamaOwnedListener $Child 11434 } 'The exact foreground runtime exited before readiness.'
	$Child.Lives = 1
	Assert-Refused { Assert-OllamaOwnedListener $Child 11434 } 'The retained runtime ended during listener admission.'
}

Test-Case 'behind the relay, the server is the program the relay started' {
	New-Scene
	$Relay = New-Program 7
	[void](New-Program 8 'c:\O\ollama.exe')
	$World.Port = { & $Listen 8 }; $World.Parents = @{ 8 = 7 }
	$Server = Get-OllamaRelayServer $Relay 11434 'C:\o\ollama.exe'
	Assert-Equal @($Server.Id, @([Scene]::Told)) @(8, @('handle 8')) 'and it is held'
	$No = 'The loopback listener is not the daemon of the exact relay.'
	$World.Parents = @{ 8 = 6 }
	Assert-Refused { Get-OllamaRelayServer $Relay 11434 'C:\o\ollama.exe' } $No
	$World.Parents = @{ 8 = 7 }
	Assert-Refused { Get-OllamaRelayServer $Relay 11434 'C:\other\ollama.exe' } $No
	Assert-Equal @([Scene]::Told | Where-Object { $_ -eq 'dispose 8' }).Count 2 'a refused one is let go'
	foreach ($Port in { }, { & $Listen 8; & $Listen 8 }) { $World.Port = $Port; Assert-Refused { Get-OllamaRelayServer $Relay 11434 'x' } 'The loopback listener is not the exact foreground runtime.' }
}

Test-Case 'the server is asked directly, and must answer well' {
	New-Scene
	Test-OllamaRuntimeHttp @{ port = 11434 } 70
	Assert-Equal @([Scene]::Told) @('get http://127.0.0.1:11434/api/version 70 70', 'answered')
	[Scene]::Status = 503
	Assert-Refused { Test-OllamaRuntimeHttp @{ port = 1 } 70 } 'The owned runtime readiness response was refused.'
	Assert-Equal @([Scene]::Told | Where-Object { $_ -eq 'answered' }).Count 2 'a refused answer is closed too'
}

Test-Case 'the files stay held until the last program ended' {
	New-Scene; [Spoken]::Clear()
	foreach ($Count in 3, 2, 1) { [Scene]::Members.Enqueue($Count) }
	Wait-OllamaRuntimeDescendants
	Assert-Equal @($World.Slept, [Spoken]::Error()) @('50 50 ', '')
	New-Scene
	foreach ($Count in -1, 0, 2, 1) { [Scene]::Members.Enqueue($Count) }
	Wait-OllamaRuntimeDescendants
	Assert-Equal @($World.Slept, [Spoken]::Error().Trim()) @('50 50 50 ', 'Owned runtime retains image leases: exact job accounting is unavailable.') 'said once'
}

Test-Case 'a relay is asked once, for a time, and never outlives its answer' {
	New-Scene
	$World.Probe = New-Program 5
	$World.Probe.StandardOutput.Text = 'required ntlm'; $World.Probe.ExitCode = 3
	$World.Start = $null
	[Scene]::Starts = { param($Start) $World.Start = $Start; $World.Probe }
	Assert-Equal (Invoke-OllamaRelayProbe 'C:\relay.exe' 'probe x' 400) @{ ExitCode = 3; Stdout = 'required ntlm' }
	Assert-Equal @($World.Start.UseShellExecute, $World.Start.CreateNoWindow, $World.Start.RedirectStandardOutput) @($false, $true, $true) 'without a window'
	Assert-Equal @([Scene]::Told) @('start C:\relay.exe probe x', 'wait 5 400', 'wait 5', 'dispose 5')
	[Scene]::Told.Clear(); $World.Probe.Ends = $false
	Assert-Equal (Invoke-OllamaRelayProbe 'C:\relay.exe' 'probe x' 400) @{ ExitCode = $null; Stdout = $null }
	Assert-Equal @([Scene]::Told) @('start C:\relay.exe probe x', 'wait 5 400', 'kill 5', 'wait 5', 'dispose 5')
	[Scene]::Starts = { throw 'blocked' }
	Assert-Equal (Invoke-OllamaRelayProbe 'C:\relay.exe' 'x' 1) @{ ExitCode = $null; Stdout = $null }
}

Test-Case 'a route that is not whole stops the start, and is not guessed' {
	. (Get-RepoPath 'ergoptia.windows' 'vendor', 'ergopti_route_plan.ps1')
	$World.Route = @{ Kind = 'proxy'; Endpoint = 'http://p:1/'; Source = 'system_proxy' }
	$Ask = { Get-ErgoptiOwnedProxyEnvironment @('https://a.example') { @{ Ok = $true; Routes = @($World.Route) } } { } { $true } }
	Assert-Equal (& $Ask).Proxy 'http://p:1'
	$World.Route.Remove('Source')
	$Proxy = 'nothing'; try { $Proxy = (& $Ask).Proxy } catch { }
	Assert-Equal $Proxy 'nothing'
}

Complete-Test
