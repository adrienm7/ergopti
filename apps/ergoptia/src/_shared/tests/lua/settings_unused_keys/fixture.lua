--- _shared/tests/lua/settings_unused_keys/fixture.lua

--- ==============================================================================
--- MODULE: Unused Keys Cleanup Fixture
--- DESCRIPTION:
--- Runs one whole cleanup over a virtual disk and checks what it offered, what it
--- left and what it backed up.
--- ==============================================================================

--- Builds the cleanup check over a driver's test helpers.
--- @param helpers table Driver test API.
--- @return function cleans Cleans a source and checks the offered paths and the bytes left.
return function(helpers)
	local Engine = require("settings.engine.migration.unused_keys")
	local PATH = "/virtual/unused_keys_fix/config.toml"

	--- Previews a source whose readers consume hotstrings.trigger_char, then
	--- cleans everything offered through the whole transaction.
	--- @param source string Exact configuration bytes.
	--- @return table result Outcome of the removal.
	--- @return table files Bytes left on the virtual disk, by path.
	--- @return table offered Paths offered, in order.
	local function clean(source)
		local files = { [PATH] = source }
		local options = {
			path = PATH, stamp = "S", whole_unread_roots = true,
			collect = function(_, mark) mark("hotstrings", "trigger_char") end,
			read = function(path)
				if files[path] == nil then return nil, "absent" end
				return files[path], "ok"
			end,
			create_backup = function(path, content) files[path] = content; return true end,
			publish = function(path, content) files[path] = content; return true end,
		}
		local scan = Engine.find(options)
		helpers.assert_eq(scan.status, "ok")
		local offered = {}
		for index, entry in ipairs(scan.keys) do offered[index] = table.concat(entry.path, ".") end
		options.keys = scan.keys
		return Engine.remove(options), files, offered
	end

	--- Expects everything offered to be removed and the backup to be exact.
	local function cleans(source, offered, left)
		local result, files, listed = clean(source)
		helpers.assert_eq(listed, offered)
		helpers.assert_eq({ result.status, result.removed }, { "removed", #offered })
		helpers.assert_eq(files[PATH], left)
		helpers.assert_eq(files[Engine.backup_path(PATH, "S")], source)
	end

	return cleans
end
