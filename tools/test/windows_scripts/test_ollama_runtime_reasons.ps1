# tools/test/windows_scripts/test_ollama_runtime_reasons.ps1

# ==============================================================================
# MODULE: Why the Ollama Server Is Not Started
# DESCRIPTION:
# ollama-runtime-launch.ps1 run whole, for the rule that refuses and the moment it
# does: before anything is opened, before the server starts, before it is asked,
# before its receipt is shown. The rule is read from the errors of PowerShell: the
# program itself only prints their type.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/held_readers.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_runtime.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_launch.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_watch.ps1')
. (Join-Path $PSScriptRoot 'lib/planned_clock.ps1')
$Models = "$ManagedFolder\models"
$Late = 'The original runtime readiness deadline expired.'
$Other = 'The loopback listener is not the exact foreground runtime.'

<#
.SYNOPSIS
A start whose helper has its hooks.
#>
function New-Watched { New-Launch; [Clock]::Plan(0); $World.Helper = Add-Hooks; [Drive]::Calls.Clear() }

<#
.SYNOPSIS
Requires a start to be refused for this reason; gives whether its server was started and its receipt written.
#>
function Get-Refusal([string]$Reason, [hashtable]$Change = @{}, [string]$What = '') {
	$Run = Invoke-Launch $Change
	Assert-Equal $Run.code 1 "$What $($World.Why)"
	Assert-Reason $Reason $What
	return "$(if ($World.Start) { 'started' } else { 'not started' }), $(if ([Drive]::Calls -ccontains "create $ReceiptFile") { 'signed' } else { 'not signed' })"
}

Test-Case 'the start is refused by the rule it breaks' {
	foreach ($Pair in @(@{ ManagedHelperSha256 = '0' * 64 }, 'The captured managed runtime helper changed.'), @(@{ RootIdentity = 'x' }, 'The originating managed root was replaced.'), @(@{ RuntimeTicket = 'x' }, 'Runtime start requires its fresh admitted ticket and original clock.'), @(@{ StartedTick = 0 }, 'Runtime start requires its fresh admitted ticket and original clock.'),
		@(@{ ProxyPolicySha256 = '0' * 64 }, 'A captured runtime declaration changed.'), @(@{ ProxyRelayPath = 'C:\app\relay.exe' }, 'The relay requires its captured absolute path and digest.')) {
		New-Watched
		Assert-Equal (Get-Refusal $Pair[1] $Pair[0] (Format-Value $Pair[0])) 'not started, not signed'
	}
	New-Watched; [Scene]::Members.Enqueue(2)
	Assert-Equal (Get-Refusal 'Runtime launch must be the sole live member of its new canonical job.') 'not started, not signed'
	New-Watched; Write-WindowsFile $ReceiptFile 'x'
	Assert-Equal (Get-Refusal 'The fresh runtime receipt already exists.') 'not started, not signed'
	New-Watched; $World.Port = { & $Listen 9 }
	Assert-Equal (Get-Refusal 'Managed runtime refuses a pre-existing listener; its owner is unchanged.') 'not started, not signed'
	New-Watched; $World.Owned = @{ Ok = $false; Reason = 'route_invalid' }
	Assert-Equal (Get-Refusal 'The owned runtime proxy was refused: route_invalid') 'not started, not signed'
	New-Watched; Write-WindowsFile 'C:\app\origins.json' '{"route_lookup_budget_seconds":0,"clients":{"ollama":["https://a/"]}}'
	Assert-Equal (Get-Refusal 'The route lookup budget is invalid.') 'not started, not signed'
	New-Watched; Write-WindowsFile 'C:\app\origins.json' '{"clients":{"ollama":["https://a/"]}}'
	Assert-Equal (Get-Refusal "The property 'route_lookup_budget_seconds' cannot be found on this object. Verify that the property exists.") 'not started, not signed'
	New-Watched; $World.Port = { Write-Error 'The table of the ports is not whole.' }
	Assert-Equal (Get-Refusal 'The table of the ports is not whole.') 'not started, not signed' 'an error that Windows only writes'
	New-Watched; $World.Child.Lives = 1; $World.Port = { }
	Assert-Equal (Get-Refusal 'The foreground runtime ended without an owned readiness receipt.') 'started, not signed'
}

Test-Case 'nothing is made for a request that is late, or in a folder that is gone' {
	New-Watched
	[void](Get-Refusal $Late @{ StartedTick = 1001 })
	Assert-Equal @([Drive]::Exists([Drive]::At($Models)), @([Drive]::Calls | Where-Object { $_ -match '^(?:hold|lease) folder' })) @($false, @()) 'what it opened'
	New-Watched
	$Gone = "$Local\$AppName\other"
	Assert-Equal @((Invoke-Launch @{ ManagedRoot = $Gone }).code, [Drive]::Exists([Drive]::At($Gone))) @(1, $false) 'a folder that is gone is not made again'
}

Test-Case 'the models are kept in a private folder, made once' {
	New-Watched
	Assert-Equal @((Invoke-Launch).code, $World.Directory) @(5, [System.IO.Path]::GetDirectoryName($Launcher)) $World.Why
	Assert-Unheld
	$Folders = @([Drive]::Calls | Where-Object { $_ -match '^(?:hold|lease) folder .*(?:models|versions\\[^\\]+)$' })
	Assert-Equal $Folders @("lease folder $($World.Published.version_path)", "hold folder $Models") 'the version cannot be moved, the models can be read'
	$World.Glances = 0; $World.Child.Lives = [int]::MaxValue
	Assert-Equal (Invoke-Launch).code 5 "a folder that is there is used; $($World.Why)"
	$World.Glances = 0
	[Drive]::SetList($Models, "O:${Sid}D:(A;OICIID;FA;;;SY)(A;OICIID;FA;;;BA)(A;OICIID;FA;;;${Sid})")
	$World.Start = $null
	Assert-Equal @((Invoke-Launch).code, $World.Start) @(1, $null) 'one that others can write is not'
	Assert-Reason 'The managed directory has untrusted owner or inheritance.'
}

Test-Case 'the lookups share one time, and each question has its own' {
	New-Watched
	$World.Lookup = { function Resolve-ErgoptiNativeNetworkRoutes($Origin, $Left) { "left $Left" } }
	[Clock]::Plan(5)
	Assert-Equal @((Invoke-Launch @{ ProxyListProbeMs = 1 }).code, $World.Asked[1], $World.Asked[3]) @(5, 'left 2995', 'reach http://p/ 1')
	New-Watched
	$World.Owned = @{ Ok = $true; Mode = 'relay'; Proxy = 'http://relay.example:8080'; Environment = [ordered]@{ HTTPS_PROXY = 'x' } }; $World.Tunnel = 'windows_login'
	$World.Reply = @{ Status = 'refused'; Reason = 'login_denied' }
	Assert-Equal (Invoke-Launch ($Relays + @{ DeadlineMs = 101 })).code 5 $World.Why
	Assert-Equal @(($World.Asked -ccontains 'tunnel http://relay.example:8080 registry.example:443 1'), ([Scene]::Told -ccontains 'wait 5 1')) @($true, $true) "the last instant: $($World.Asked -join ' / ')"
}

Test-Case 'a server is held as soon as it starts' {
	New-Watched
	Assert-Equal (Invoke-Launch).code 5
	$At = [array]::FindIndex([string[]]@([Scene]::Told), [Predicate[string]] { $args[0].StartsWith('start ') })
	Assert-Equal @([Scene]::Told)[$At + 1] 'handle 7'
}

Test-Case 'a receipt is one whole line' {
	New-Watched
	$World.Port = { if ($World.Glances -eq 6) { $World.Line = [System.IO.File]::ReadAllText([Drive]::At($ReceiptFile)) }; if ($World.Glances -gt 2) { & $Listen 7 } }
	Assert-Equal (Invoke-Launch @{ StartedTick = 1 }).code 5 "from the first instant of the clock; $($World.Why)"
	Assert-Equal ($World.Line -cmatch '^\{[^\r\n]+\}\n\z') $true $World.Line
}

Test-Case 'time that runs out stops the start where it stands' {
	New-Watched
	$World.Lookup = { function Resolve-ErgoptiNativeNetworkRoutes { 'asked' }; function Test-ErgoptiRelayReachable { [Scene]::Now = 99999 } }
	Assert-Equal (Get-Refusal $Late) 'not started, not signed' 'while its route is looked for'
	# The looks at the port: none before the start, none yet, found, admitted, admitted again, admitted once signed.
	foreach ($Pair in @(4, 'started, not signed'), @(6, 'started, signed')) {
		New-Watched; $World.At = $Pair[0]
		$World.Port = { if ($World.Glances -eq $World.At) { [Scene]::Now = 99999 }; if ($World.Glances -gt 2) { & $Listen 7 } }
		Assert-Equal (Get-Refusal $Late @{} "at look $($Pair[0])") $Pair[1] "at look $($Pair[0])"
		Assert-Equal ([System.IO.File]::Exists([Drive]::At($ReceiptFile))) $false 'no receipt is left'
	}
}

Test-Case 'a port that another program takes stops the start where it stands' {
	foreach ($Case in @(4, 'started, not signed', $false), @(5, 'started, not signed', $true), @(6, 'started, signed', $true)) {
		New-Watched; $World.At = $Case[0]
		$World.Port = { if ($World.Glances -gt 2) { & $Listen $(if ($World.Glances -ge $World.At) { 8 } else { 7 }) } }
		Assert-Equal @((Get-Refusal $Other @{} "at look $($Case[0])"), (@(@([Scene]::Told) -match '^get ').Count -gt 0)) @($Case[1], $Case[2]) "at look $($Case[0]), and whether it was asked"
	}
}

$Swap = { param([string]$Real) $Bytes = [System.IO.File]::ReadAllBytes($Real); [System.IO.File]::Move($Real, "$Real.old"); [System.IO.File]::WriteAllBytes($Real, $Bytes) }
$Rewrite = { param([string]$Real) [System.IO.File]::WriteAllText($Real, 'theirs') }

Test-Case 'a receipt is shown and erased only while it is the same file, with the same words' {
	foreach ($Change in $Swap, $Rewrite) {
		foreach ($Pair in @($false, 'The exact runtime readiness file was replaced.'), @($true, 'Runtime receipt retirement cannot delete a replaced file.')) {
			New-Watched; $World.Change = $Change; $World.When = $Pair[0]; $World.Abandons = $true
			$World.BeforeRead = { param($Path, $Retire) if ($Path -ceq $ReceiptFile -and $World.When -is [bool] -and $Retire -eq $World.When) { & $World.Change ([Drive]::At($Path)); $World.When = $null } }
			$Run = Invoke-Launch
			$Why = @($global:Error | ForEach-Object { $_.Exception.Message })
			Assert-Equal @($Run.code, ($Why -ccontains $Pair[1]), [System.IO.File]::Exists([Drive]::At($ReceiptFile))) @(1, $true, $true) "$($Pair[1]) with$Change; $($Why -join ' / ')"
		}
	}
	New-Watched
	[Drive]::Refuse('read', $ReceiptFile, 1, 5)
	Assert-Equal @((Invoke-Launch).code, [System.IO.File]::Exists([Drive]::At($ReceiptFile)), @([Drive]::Calls | Where-Object { $_ -ceq "lease $ReceiptFile" })) @(1, $true, @()) 'one that cannot be read back is left to the driver'
}

Test-Case 'a receipt that is not erased is let go' {
	New-Watched; $World.When = $true
	$World.BeforeRead = { param($Path, $Retire) if ($Path -ceq $ReceiptFile -and $Retire) { & $Rewrite ([Drive]::At($Path)) } }
	$Open = $null
	try { [void](Invoke-Launch) } catch { $Open = @([Drive]::Held) }
	[Drive]::Held.Clear()
	Assert-Equal @(($Open.Count -gt 0), ($Open -ccontains "lease $ReceiptFile")) @($true, $false) 'the rest ends with the process'
}

Test-Case 'a receipt that cannot be written whole is not left behind' {
	New-Watched
	[Drive]::Refuse('write', $ReceiptFile, 1, 112)
	Assert-Equal @((Invoke-Launch).code, [System.IO.File]::Exists([Drive]::At($ReceiptFile))) @(1, $false) "on a full disk; $($World.Why)"
	Assert-Equal ([string]$World.Why -cmatch '"Write"') $true "the reason is the disk; $($World.Why)"
	New-Watched
	$World.Owned.Mode = [string][char]0xd800
	Assert-Equal @((Invoke-Launch).code, [System.IO.File]::Exists([Drive]::At($ReceiptFile))) @(1, $false) 'words that cannot be written are not replaced by others'
}

Test-Case 'a folder that Windows does not let go is told' {
	foreach ($Pair in @($Models, 'The models directory retains native close debt.'), @('version', 'The published runtime retains native close debt.')) {
		New-Watched; $World.Abandons = $true
		[Drive]::Refuse('close', $(if ($Pair[0] -eq 'version') { $World.Published.version_path } else { $Pair[0] }), 1, 5)
		Assert-Equal (Get-Refusal $Pair[1]) 'started, signed'
	}
}

Test-Case 'a version without its program is not started' {
	New-Watched
	$Folder = $World.Published.version_path
	$Kept = [System.IO.File]::ReadAllText([Drive]::At("$Folder\prepared.json")) | ConvertFrom-Json
	$Kept.files = @($Kept.files | Where-Object { $_.path -ne 'ollama.exe' })
	Write-WindowsFile "$Folder\prepared.json" ($Kept | ConvertTo-Json -Depth 9)
	[System.IO.File]::Delete([Drive]::At("$Folder\ollama.exe"))
	Assert-Equal (Get-Refusal 'The exact executable inventory is incomplete.' @{ ManifestSha256 = Get-FileDigest "$Folder\prepared.json" }) 'not started, not signed'
}

Complete-Test
