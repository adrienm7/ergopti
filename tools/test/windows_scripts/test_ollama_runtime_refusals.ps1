# tools/test/windows_scripts/test_ollama_runtime_refusals.ps1

# ==============================================================================
# MODULE: An Ollama Server That Is Not Started
# DESCRIPTION:
# What makes ollama-runtime-launch.ps1 refuse: a file, a clock, a job or a port that
# is not as it was admitted, and a server that is not its own, that dies, or whose
# receipt somebody replaced.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/windows_disk.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_files.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_runtime.ps1')
. (Join-Path $PSScriptRoot 'lib/ollama_launch.ps1')

Test-Case 'nothing starts unless all is as it was admitted' {
	foreach ($Change in @{ ManagedHelperSha256 = '0' * 64 }, @{ RootIdentity = 'x' }, @{ StageIdentity = 'x' }, @{ ManifestSha256 = '0' * 64 }, @{ RuntimeTicket = 'x' }, @{ RuntimeTicket = "$Runtime`n" }, @{ StartedTick = 0 }, @{ StartedTick = 1001 }, @{ DeadlineMs = 100 }, @{ ServeEnvironmentSha256 = '0' * 64 }, @{ VendorSha256 = '0' * 64 },
		@{ ProxyPolicySha256 = '0' * 64 }, @{ UpdaterDefaultsSha256 = '0' * 64 }, @{ RouteOriginsSha256 = '0' * 64 }, @{ ProxyRelayPath = 'C:\app\relay.exe'; ProxyRelaySha256 = '0' * 64 }) {
		New-Launch
		$Run = Invoke-Launch $Change
		Assert-Equal @($Run.code, $Run.said, $World.Start) @(1, $Refused, $null) (Format-Value $Change)
	}
	New-Launch
	[Scene]::Members.Enqueue(2)
	Assert-Equal @((Invoke-Launch).code, $World.Start) @(1, $null) 'beside another program of the job'
	New-Launch
	Write-WindowsFile $ReceiptFile 'x'
	Assert-Equal @((Invoke-Launch).code, $World.Start, [System.IO.File]::Exists([Drive]::At($ReceiptFile))) @(1, $null, $true) 'over the receipt of another'
	New-Launch
	$World.Port = { & $Listen 9 }
	Assert-Equal @((Invoke-Launch).code, $World.Start) @(1, $null) 'on a port another program holds'
	New-Launch
	foreach ($Budget in '0', '-1') { New-Launch; Write-WindowsFile 'C:\app\origins.json' ('{"route_lookup_budget_seconds":' + $Budget + ',"clients":{"ollama":["https://a/"]}}'); Assert-Equal @((Invoke-Launch).code, $World.Start) @(1, $null) "a lookup of $Budget seconds" }
	New-Launch
	$World.Owned = @{ Ok = $false; Reason = 'route_invalid' }
	Assert-Equal @((Invoke-Launch).code, $World.Start) @(1, $null) 'without a route'
}

Test-Case 'a server that is not its own, or that dies, is never signed for' {
	New-Launch
	$World.Port = { if ($World.Glances -gt 1) { & $Listen 8 } }
	Assert-Equal @((Invoke-Launch).code, ([Drive]::Calls -ccontains "create $ReceiptFile")) @(1, $false)
	New-Launch
	$World.Child.Lives = 1
	$World.Port = { }
	$Run = Invoke-Launch
	Assert-Equal @($Run.code, $Run.said, $World.Slept) @(1, $Refused, '50 ')
	New-Launch
	[Scene]::Status = 500
	Assert-Equal @((Invoke-Launch).code, ([Drive]::Calls -ccontains "create $ReceiptFile")) @(1, $false)
	New-Launch
	[Scene]::Members.Enqueue(1); [Scene]::Members.Enqueue(3); [Scene]::Members.Enqueue(1)
	Assert-Equal @((Invoke-Launch).code, $World.Slept) @(5, '50 50 ') 'its last descendant is waited for'
}

Test-Case 'a receipt that was replaced is neither shown nor erased' {
	New-Launch
	# The refusal comes while it closes: what is left ends with the process, at once.
	$World.Abandons = $true
	$World.Port = { if ($World.Glances -gt 2) { if ($World.Glances -eq 6) { $Real = [Drive]::At($ReceiptFile); [System.IO.File]::Move($Real, "$Real.old"); [System.IO.File]::WriteAllText($Real, 'theirs') }; & $Listen 7 } }
	Assert-Equal @((Invoke-Launch).code, (& { [System.IO.File]::ReadAllText([Drive]::At($ReceiptFile)) })) @(1, 'theirs')
}

Complete-Test
