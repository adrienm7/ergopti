; tests/unit/metrics/engine/capture/test_state_sources.ahk

; ==============================================================================
; MODULE: State Source Tests
; DESCRIPTION:
; The sources that watch the computer for the metrics, each in a process whose
; pointer, sound, network, screens and registry are recorded doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Mouse capture: buttons, wheel, way and rests (sources-mouse)", ChildCases_Run.Bind("capture\mouse_capture_body.ahk", 18))
Test("Sound, capture and load: what is noted of the computer (sources-computer)", ChildCases_Run.Bind("capture\av_sensors_body.ahk", 12))
Test("Network state: Wi-Fi, connection and VPN (sources-network)", ChildCases_Run.Bind("capture\network_state_body.ahk", 9))
Test("Window topology: desktops, screens and places (sources-windows)", ChildCases_Run.Bind("capture\window_topology_body.ahk", 14))
Test("Device identity: the computer the metrics belong to (sources-device)", ChildCases_Run.Bind("capture\device_identity_body.ahk", 6))
