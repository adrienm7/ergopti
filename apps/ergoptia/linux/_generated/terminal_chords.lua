--- _generated/terminal_chords.lua
--- AUTO-GENERATED from _shared/shortcuts/data/actions/terminal_chords.toml.
--- DO NOT EDIT BY HAND — run `npm run codegen:terminal-chords` to refresh.

--- ==============================================================================
--- MODULE: Terminal Chords (Linux)
--- DESCRIPTION:
--- What Copy and Paste send to a terminal, by the last part of its application
--- id, "" when it has no such chord. `fallback` is any other terminal's,
--- `unnamed` the Copy of a window whose application is unknown.
--- ==============================================================================

return {
	unnamed = "ctrl+Insert",
	fallback = { copy = "ctrl+shift+c", paste = "ctrl+shift+v" },
	apps = {
		["terminal"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["gnome-terminal"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["gnome-terminal-server"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["gnome-terminal-"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["console"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["kgx"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["ptyxis"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["tilix"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["terminator"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["xfce4-terminal"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["mate-terminal"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["lxterminal"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["sakura"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["guake"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["tilda"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["blackbox"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["konsole"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["yakuake"] = { copy = "ctrl+Insert", paste = "ctrl+shift+v" },
		["alacritty"] = { copy = "ctrl+shift+c", paste = "ctrl+shift+v" },
		["kitty"] = { copy = "ctrl+shift+c", paste = "ctrl+shift+v" },
		["foot"] = { copy = "ctrl+shift+c", paste = "ctrl+shift+v" },
		["footclient"] = { copy = "ctrl+shift+c", paste = "ctrl+shift+v" },
		["wezterm"] = { copy = "ctrl+shift+c", paste = "ctrl+shift+v" },
		["wezterm-gui"] = { copy = "ctrl+shift+c", paste = "ctrl+shift+v" },
		["st"] = { copy = "ctrl+shift+c", paste = "ctrl+shift+v" },
		["st-256color"] = { copy = "ctrl+shift+c", paste = "ctrl+shift+v" },
		["urxvt"] = { copy = "ctrl+alt+c", paste = "ctrl+alt+v" },
		["xterm"] = { copy = "", paste = "" },
		["uxterm"] = { copy = "", paste = "" },
		["rxvt"] = { copy = "", paste = "" },
	},
}
