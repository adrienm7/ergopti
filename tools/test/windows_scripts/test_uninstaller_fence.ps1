# tools/test/windows_scripts/test_uninstaller_fence.ps1

# ==============================================================================
# MODULE: The Fence Around the Uninstaller's Tests
# DESCRIPTION:
# The tests of ergopti_uninstall.ps1 run code that erases folders, mutants of it
# included. This one shows that the doubles under them refuse whatever lies
# outside the folder of the test, before any of them runs such code.
# ==============================================================================

. (Join-Path $PSScriptRoot 'lib/world.ps1')
. (Join-Path $PSScriptRoot 'lib/uninstaller.ps1')

Test-Case 'nothing outside the folder of the test can be named to the fence' {
	Assert-Equal ([Fence]::Inside("$($World.Folder)/x")) "$($World.Folder)/x"
	# These names exist nowhere: the fence is asked, and nothing is erased.
	foreach ($Outside in "$($World.Root)-sibling/x", "$($World.Folder)/../../absent-$PID", "/absent-$PID/x", "absent-$PID", $World.Root) {
		$Said = $null
		try { [void][Fence]::Inside($Outside) } catch { $Said = $_.Exception.InnerException.Message }
		Assert-Equal ($Said -cmatch '^FENCE: ') $true "« $Outside »"
	}
	foreach ($Folder in '/', '/home', [System.IO.Path]::GetTempPath()) {
		$Said = $null
		try { [Fence]::Set($Folder) } catch { $Said = $_.Exception.InnerException.Message }
		Assert-Equal $Said "No fence around $Folder"
	}
}

Test-Case 'the functions that erase go through it' {
	$Absent = "/absent-$PID"
	foreach ($Body in { Remove-ErgoptiTreeWithoutLinks $Absent }, { Remove-Item -LiteralPath $Absent }) {
		$Said = $null
		try { & $Body } catch { $Said = $_.Exception.GetBaseException().Message }
		Assert-Equal $Said "FENCE: $Absent is outside the folder of the test"
	}
}

Complete-Test
