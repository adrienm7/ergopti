--- tests/unit/settings/migration/test_legacy_folder_shortcuts_mutation.lua

--- ==============================================================================
--- MODULE: Legacy Folder Shortcuts And Settings Details
--- DESCRIPTION:
--- The migration closes what it reads, keeps a clone whose rewritten shortcut
--- still names the old folder wherever that name stands, and puts back only the
--- settings whose folders go back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Migration = require("settings.engine.migration.legacy_folder_migration")
local AppDirs = require("core.fs._generated.app_dirs")

local NEWEST, NAME = AppDirs.migration.former_linux[1], AppDirs.linux.folder_name
local CONFIG_KEY, LOGS_KEY = "paths.config_dir", AppDirs.linux_storage_key
local CATALOGUE = { profile_folder = "clones", window_class_prefix = "app-clone-" }

--- Moves the one clone of a data home whose launcher holds `text`.
--- @return table report, table effects What was written or renamed.
local function move_one(data_home, id, text)
	local old_clones = data_home .. "/" .. NEWEST .. "/clones"
	local launcher = old_clones .. "/" .. id .. "/launch.sh"
	local report, effects = { moved = {}, backed_up = {}, kept = {}, removed = {} }, {}
	Migration.move_clones(data_home, report, {
		exists = function(path) return path == old_clones or path == launcher end,
		list = function() return { id } end,
		read = function() return text end,
		write = function(path) effects[#effects + 1] = "write " .. path; return true end,
		make_dir = function() return true end,
		rename = function(from) effects[#effects + 1] = "rename " .. from; return true end,
		remove_empty_dir = function() return false end,
	}, CATALOGUE)
	return report, effects
end

helpers.describe("legacy folder shortcuts", function()
	helpers.it("closes the file it read", function()
		local path = os.tmpname()
		local real_open, closed = io.open, 0
		local ports = Migration.native_ports()
		io.open = function(name, mode)
			local file = assert(real_open(name, mode))
			return { read = function(_, what) return file:read(what) end,
				close = function() closed = closed + 1; return file:close() end }
		end
		local ok, text = pcall(ports.read, path)
		io.open = real_open
		os.remove(path)
		helpers.assert_eq({ ok, text, closed }, { true, "", 1 })
	end)

	helpers.it("keeps a clone whose rewritten text begins with the old folder again", function()
		-- A data home and a clone id chosen so that the new folder's first
		-- characters complete an old one cut short just before them: the old name
		-- then stands at the very start of the rewritten text, and nowhere else.
		local data_home, id = "/clones", NAME
		local old = data_home .. "/" .. NEWEST .. "/clones/" .. id
		local text = old:sub(1, #old - #(data_home .. "/" .. id)) .. old .. "\n"
		local report, effects = move_one(data_home, id, text)
		helpers.assert_eq(report.clones_kept, { { from = old, shortcut = old .. "/launch.sh" } })
		helpers.assert_eq({ effects, report.moved }, { {}, {} })
	end)

	helpers.it("leaves an accepted setting on its moved folder when another one goes back", function()
		local root = os.tmpname()
		os.remove(root)
		local ok, failure = pcall(function()
			local config, logs = root .. "/config/" .. NEWEST .. "/mine", root .. "/state/" .. NEWEST .. "/logs"
			for _, path in ipairs({ config .. "/config.toml", logs .. "/a.log" }) do
				assert(os.execute("mkdir -p -- '" .. path:match("^(.*)/") .. "'"))
				local file = assert(io.open(path, "wb"))
				assert(file:write("mine"))
				assert(file:close())
			end
			local values, accepted = { [CONFIG_KEY] = config, [LOGS_KEY] = logs }, 0
			local report = Migration.run({ cloner_catalogue = CATALOGUE,
				-- The store takes one write of the configuration folder and no other.
				storage = { get = function(key) return values[key] end,
					set = function(key, value)
						if key == LOGS_KEY or accepted == 1 then return false end
						values[key], accepted = value, accepted + 1
						return true
					end },
				config_paths = {
					config_home = function() return root .. "/config" end, state_home = function() return root .. "/state" end,
					data_home = function() return root .. "/data" end, cache_home = function() return root .. "/cache" end,
					cache = function() return root .. "/cache/" .. NAME end } })
			local moved = root .. "/config/" .. NAME .. "/mine"
			helpers.assert_eq(values, { [CONFIG_KEY] = moved, [LOGS_KEY] = logs })
			helpers.assert_eq(report.relocated, { { key = CONFIG_KEY, from = config, to = moved } })
			helpers.assert_eq(report.failures, {}, "a folder that stays has no setting to write again")
		end)
		os.execute("rm -rf -- '" .. root .. "'")
		if not ok then error(failure, 0) end
	end)
end)
