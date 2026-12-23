; tests/unit/gestures/engine/test_restart_worker_device_tree.ahk

; ==============================================================================
; MODULE: Gesture Touchpad-Restart Worker Device Tree Regression Test
; DESCRIPTION:
; Regression guard for touchpad-restart-nested-devices: on an ELAN I2C touchpad
; the worker's device filter matched both the « I2C HID » bus device and its
; own child, the « Microsoft Input Configuration Device ». Disabling the parent
; removes the child, so enabling the child then threw « device not present »,
; the catch turned a working restart into exit code 1, and the driver showed
; « Touchpad restart failed » although the touchpad had restarted.
;
; SCOPE: behavioural. The real worker built by _GestureRestartBuildPsScript runs
; in Windows PowerShell with the PnP cmdlets replaced by functions that model a
; device tree: a device is present only while no ancestor is disabled.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================================
; ===============================================
; ======= 1/ A device tree for the worker =======
; ===============================================
; ===============================================

; PowerShell functions shadow the PnP cmdlets of the same name. The tree is the
; one of the reporting machine: the configuration collection under its bus.
; FailDisable names a device whose disable is refused with a French message.
_GRT_Stubs(StatePath, FailDisable) {
	Stubs := "
	(
$GrtDevices = @(
  [pscustomobject]@{ InstanceId = 'HID\ELAN2204&COL04\4&2ABCB97B&0&0003'; FriendlyName = 'Microsoft Input Configuration Device'; Class = 'HIDClass'; Parent = 'ACPI\ELAN2204\5' },
  [pscustomobject]@{ InstanceId = 'ACPI\ELAN2204\5'; FriendlyName = 'Périphérique I2C HID'; Class = 'HIDClass'; Parent = 'ACPI\PNP0C50\0' })
$GrtDisabled = @{}
$GrtOps = New-Object System.Collections.Generic.List[string]
function GrtDevice($Id) { foreach ($d in $GrtDevices) { if ($d.InstanceId -eq $Id) { return $d } }; return $null }
function GrtPresent($Id) {
  $d = GrtDevice $Id
  while ($d -ne $null) { $d = GrtDevice $d.Parent; if ($d -ne $null -and $GrtDisabled.ContainsKey($d.InstanceId)) { return $false } }
  return $true
}
function GrtSave { [System.IO.File]::WriteAllText('__STATE__', ((@($GrtDisabled.Keys) -join ',') + '|' + ($GrtOps -join ',')), (New-Object System.Text.UTF8Encoding $false)) }
function Get-PnpDevice { @($GrtDevices | Where-Object { GrtPresent $_.InstanceId }) }
function Get-PnpDeviceProperty { param($InstanceId, $KeyName) if ($KeyName -ne 'DEVPKEY_Device_Parent') { throw ('unexpected key ' + $KeyName) }; [pscustomobject]@{ Data = (GrtDevice $InstanceId).Parent } }
function Disable-PnpDevice {
  param($InstanceId, [switch]$Confirm)
  if (-not (GrtPresent $InstanceId)) { throw ('Disable: device ' + $InstanceId + ' is not present.') }
  if ($InstanceId -eq '__FAIL__') { throw 'Accès refusé.' }
  $GrtDisabled[$InstanceId] = $true; $GrtOps.Add('disable ' + $InstanceId); GrtSave
}
function Enable-PnpDevice {
  param($InstanceId, [switch]$Confirm)
  if (-not (GrtPresent $InstanceId)) { throw ('Enable: device ' + $InstanceId + ' is not present.') }
  $GrtDisabled.Remove($InstanceId); $GrtOps.Add('enable ' + $InstanceId); GrtSave
}
function Start-Sleep { param($Milliseconds) }
GrtSave
	)"
	Stubs := StrReplace(Stubs, "__STATE__", StrReplace(StatePath, "'", "''"))
	return StrReplace(Stubs, "__FAIL__", FailDisable)
}

; Runs the real worker against the tree. Returns [result text, final state]:
; the state is "disabled ids|operations", read before the scratch is removed.
_GRT_Run(FailDisable := "") {
	Stem := A_Temp . "\ergopti_grt_" . A_TickCount . "_" . Random(1000, 999999)
	ScriptPath := Stem . ".ps1"
	ResultPath := Stem . ".result"
	StatePath := Stem . ".state"
	try {
		FileAppend(_GRT_Stubs(StatePath, FailDisable) . "`r`n" . _GestureRestartBuildPsScript(ResultPath),
			ScriptPath, "UTF-8")
		RunWait('"' . A_WinDir . '\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive '
			. '-ExecutionPolicy Bypass -File "' . ScriptPath . '"', , "Hide")
		AssertTrue(FileExist(ResultPath) != "", "the worker publishes a result")
		AssertTrue(FileExist(StatePath) != "", "the device tree stubs ran")
		return [FileRead(ResultPath, "UTF-8-RAW"), FileRead(StatePath, "UTF-8-RAW")]
	} finally {
		for Path in [ScriptPath, ResultPath, ResultPath . ".stage", StatePath]
			if FileExist(Path)
				FileDelete(Path)
	}
}





; ==================================
; ==================================
; ======= 2/ Worker outcomes =======
; ==================================
; ==================================

_GRT_NestedDevicesRestartOnce() {
	Outcome := _GRT_Run()
	State := StrSplit(Outcome[2], "|")
	AssertEqual("0", Outcome[1],
		"restarting a bus device and its own child is a success; the child disappears with its parent and must "
		. "not be enabled on its own (touchpad-restart-nested-devices). Operations: " . State[2])
	AssertEqual("", State[1], "every device is enabled again")
	AssertEqual("disable ACPI\ELAN2204\5,enable ACPI\ELAN2204\5", State[2],
		"only the topmost matching device is cycled; its children follow it")
}
Test("gestures: a touchpad whose devices nest restarts as a success (touchpad-restart-nested-devices)",
	_GRT_NestedDevicesRestartOnce)

_GRT_RefusalNamesItsCause() {
	Outcome := _GRT_Run("ACPI\ELAN2204\5")
	AssertEqual("", StrSplit(Outcome[2], "|")[1], "a refused disable leaves no device disabled")
	Lines := StrSplit(Outcome[1], "`n", "`r")
	AssertEqual("1", Lines[1], "a refused restart is a failure")
	AssertTrue(Lines.Length >= 2 && InStr(Lines[2], "Accès refusé.") > 0,
		"the failure carries PowerShell's own reason, in UTF-8, for the log: " . Outcome[1])
	Path := A_Temp . "\ergopti_grt_read_" . A_TickCount . ".result"
	FileAppend(Outcome[1], Path, "UTF-8-RAW")
	try AssertFalse(_GestureRestartReadResult(Path), "the driver reads the failure as a failure")
	finally FileDelete(Path)
}
Test("gestures: a refused touchpad restart publishes its reason (touchpad-restart-nested-devices)",
	_GRT_RefusalNamesItsCause)
