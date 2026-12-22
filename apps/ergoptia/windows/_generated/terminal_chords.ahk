; _generated/terminal_chords.ahk
; AUTO-GENERATED from _shared/shortcuts/data/actions/terminal_chords.toml.
; DO NOT EDIT BY HAND — run `npm run codegen:terminal-chords` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Terminal Chords (Windows)
; DESCRIPTION:
; What Copy and Paste send to a terminal, by its lowercase process name.
; `fallback` is any other terminal's, `unnamed` the Copy of a window whose
; process is unknown.
; ==============================================================================

; A function, not a global, so include order cannot matter.
TerminalChordsData() {
	return Map(
		"unnamed", { Key: "Insert", Mods: ["Ctrl"] },
		"fallback", Map("copy", { Key: "Insert", Mods: ["Ctrl"] }, "paste", { Key: "Insert", Mods: ["Shift"] }),
		"apps", Map(
			"windowsterminal.exe", Map("copy", { Key: "Insert", Mods: ["Ctrl"] }, "paste", { Key: "Insert", Mods: ["Shift"] }),
			"openconsole.exe", Map("copy", { Key: "Insert", Mods: ["Ctrl"] }, "paste", { Key: "Insert", Mods: ["Shift"] }),
			"conhost.exe", Map("copy", { Key: "Insert", Mods: ["Ctrl"] }, "paste", { Key: "Insert", Mods: ["Shift"] }),
			"mintty.exe", Map("copy", { Key: "Insert", Mods: ["Ctrl"] }, "paste", { Key: "Insert", Mods: ["Shift"] }),
			"kitty.exe", Map("copy", { Key: "Insert", Mods: ["Ctrl"] }, "paste", { Key: "Insert", Mods: ["Shift"] }),
			"putty.exe", Map("copy", { Key: "Insert", Mods: ["Ctrl"] }, "paste", { Key: "Insert", Mods: ["Shift"] }),
			"conemu64.exe", Map("copy", { Key: "Insert", Mods: ["Ctrl"] }, "paste", { Key: "Insert", Mods: ["Shift"] }),
			"alacritty.exe", Map("copy", { Key: "c", Mods: ["Ctrl", "Shift"] }, "paste", { Key: "v", Mods: ["Ctrl", "Shift"] }),
			"wezterm-gui.exe", Map("copy", { Key: "c", Mods: ["Ctrl", "Shift"] }, "paste", { Key: "v", Mods: ["Ctrl", "Shift"] }),
			"hyper.exe", Map("copy", { Key: "c", Mods: ["Ctrl", "Shift"] }, "paste", { Key: "v", Mods: ["Ctrl", "Shift"] }),
			"tabby.exe", Map("copy", { Key: "c", Mods: ["Ctrl", "Shift"] }, "paste", { Key: "v", Mods: ["Ctrl", "Shift"] })
		)
	)
}
