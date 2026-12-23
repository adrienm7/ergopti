; gestures/engine/radio_actions.ahk

; ==============================================================================
; MODULE: Radio Actions (Windows)
; DESCRIPTION:
; Switches the Wi-Fi or the Bluetooth radio off, or on, as the tiles of the
; quick settings do.
;
; FEATURES & RATIONALE:
; 1. The Windows.Devices.Radios API is the one way that needs no administrator
;    rights: netsh and the device manager both do.
; 2. It answers asynchronously and only to a WinRT host, so it runs in a hidden
;    Windows PowerShell whose exit is observed, never in the driver's thread.
; 3. Several radios of one kind move together, from the state of the first.
; ==============================================================================

#Requires AutoHotkey v2.0

; The Windows.Devices.Radios.RadioKind each action switches.
global GESTURE_RADIO_KINDS := Map("wifi_toggle", "WiFi", "bluetooth_toggle", "Bluetooth")

; Exit code of the worker when the computer has no radio of that kind.
global GESTURE_RADIO_ABSENT := 3

; The script of the worker; {1} is the radio kind. WinRT's IAsyncOperation is
; awaited through the generic AsTask extension, which 5.1 only reaches by
; reflection.
global GESTURE_RADIO_SCRIPT := "
(
$ErrorActionPreference = 'Stop'
[void][System.Reflection.Assembly]::Load('System.Runtime.WindowsRuntime, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089')
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -like 'IAsyncOperation*' } | Select-Object -First 1
function Wait-Operation($operation, $type) { $task = $asTask.MakeGenericMethod($type).Invoke($null, @($operation)); $task.Wait(); $task.Result }
[Windows.Devices.Radios.Radio, Windows.System.Devices, ContentType = WindowsRuntime] | Out-Null
$access = Wait-Operation ([Windows.Devices.Radios.Radio]::RequestAccessAsync()) ([Windows.Devices.Radios.RadioAccessStatus])
if ($access -ne 'Allowed') { throw ('Radio access: ' + $access) }
$all = Wait-Operation ([Windows.Devices.Radios.Radio]::GetRadiosAsync()) ([System.Collections.Generic.IReadOnlyList[Windows.Devices.Radios.Radio]])
$radios = @($all | Where-Object { $_.Kind -eq '{1}' })
if ($radios.Count -eq 0) { exit {2} }
$wanted = if ($radios[0].State -eq 'On') { 'Off' } else { 'On' }
foreach ($radio in $radios) { $set = Wait-Operation ($radio.SetStateAsync($wanted)) ([Windows.Devices.Radios.RadioAccessStatus]); if ($set -ne 'Allowed') { throw ('Radio state: ' + $set) } }
)"

; The worker's script for one action, on one line: an argument holds no break.
; @param {String} Action A GESTURE_RADIO_KINDS id.
; @returns {String}
GestureRadioScript(Action) {
	global GESTURE_RADIO_SCRIPT, GESTURE_RADIO_KINDS, GESTURE_RADIO_ABSENT
	Script := StrReplace(GESTURE_RADIO_SCRIPT, "{1}", GESTURE_RADIO_KINDS[Action])
	return StrReplace(StrReplace(Script, "{2}", GESTURE_RADIO_ABSENT), "`n", "; ")
}

; Switches the radio of one action.
GestureSysRadioToggle(Action, Sys := 0) {
	Sys := _GestureSys(Sys)
	try {
		Started := Sys.SpawnObserved(ShellRunner_WinPsPath(),
			ShellRunner_WinPsArgs("-Command", GestureRadioScript(Action)), _GestureSysRadioDone.Bind(Action))
	} catch as Err {
		LoggerError("gestures", "{1} could not start: {2}", Action, Err.Message)
		return false
	}
	if !Started {
		LoggerError("gestures", "{1}: its PowerShell worker did not start.", Action)
		return false
	}
	LoggerInfo("gestures", "{1} was requested.", Action)
	return true
}

_GestureSysRadioDone(Action, ExitCode, Output := "", *) {
	global GESTURE_RADIO_ABSENT
	if ExitCode == 0
		LoggerInfo("gestures", "{1}: done.", Action)
	else if ExitCode == GESTURE_RADIO_ABSENT
		LoggerWarn("gestures", "{1}: this computer has no such radio.", Action)
	else
		LoggerError("gestures", "{1} failed ({2}): {3}", Action, ExitCode, Trim(Output, " `t`r`n"))
}

for _RadioActionId in GESTURE_RADIO_KINDS
	GESTURE_ACTIONS[_RadioActionId] := { Fn: _GestureMakeSystemRunner(_RadioActionId,
		GestureSysRadioToggle.Bind(_RadioActionId)) }
