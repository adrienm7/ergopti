--- hotstrings/engine/catalogue/damaged_files.lua

--- ==============================================================================
--- MODULE: Damaged Hotstring Files (Linux)
--- DESCRIPTION:
--- Gives the shared reading of damaged hotstring files what only this driver can
--- do: read a file, find the shipped catalogue and notify the user.
--- ==============================================================================

return require("hotstrings.engine.catalogue.readable_source").new({
	read = function(path) return require("core.text.engine.toml_codec.writer").read_classified(path) end,
	shipped_root = function() return require("core.fs.engine.paths").shared("hotstrings/data/catalogue") end,
	exists = function(path)
		local handle = io.open(path, "rb")
		if handle then handle:close() end
		return handle ~= nil
	end,
	send = function(text)
		return require("platform.focus.application_notifier").send(text, { level = "warning" })
	end,
})
