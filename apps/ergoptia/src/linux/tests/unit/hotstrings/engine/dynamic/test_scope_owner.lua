--- tests/unit/hotstrings/engine/dynamic/test_scope_owner.lua

--- ==============================================================================
--- MODULE: Dynamic Bulk Selection Owner (Linux)
--- DESCRIPTION:
--- « Enable all » and « disable all » of the dynamic families: the file left on
--- disk, what each owner is told, every refusal with its compensation, the
--- leases taken and returned, and the undo of the last selection.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.dynamic_scope_world")
local Codec = require("core.text.engine.toml_codec")
local Shell = require("core.process.adapters.shell_runner")
local SystemCommands = require("core.process.engine.system_commands")
local Scope = require("hotstrings.engine.dynamic.scope")

local SOURCE = '[hotstrings.dynamic]\nenabled = true\nnote = "keep"\n[hotstrings.dynamic.date]\nenabled = true\n'

--- Builds an owner over a fresh config file.
--- @param world table
--- @param body function (owner, path, directory)
--- @param source string|boolean|nil Initial config; false for no file.
local function with_owner(world, body, source)
	World.in_folder(function(directory)
		local path = directory .. "/config.toml"
		if source ~= false then World.write(path, source or SOURCE) end
		local config, preferences, dynamic = World.owners(world)
		local owner = Scope.new({ path = path, backup_path = directory .. "/backup.toml",
			config = config, preferences = preferences, dynamic = dynamic })
		body(owner, path, directory)
	end)
end

--- The decoded dynamic section of a file.
local function dynamic_of(path)
	return Codec.decode(World.read(path)).hotstrings.dynamic
end

helpers.describe("dynamic bulk selection owner", function()
	helpers.it("requires every owner", function()
		local ok, failure = pcall(Scope.new, "x")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, ": dynamic bulk selection requires its owners")
		for _, missing in ipairs({ "config", "preferences", "dynamic" }) do
			local options = { config = {}, preferences = {}, dynamic = {} }
			options[missing] = "none"
			ok, failure = pcall(Scope.new, options)
			helpers.assert_eq(ok, false, missing)
			helpers.assert_contains(failure, ": dynamic bulk selection owners are incomplete", missing)
		end
	end)

	helpers.it("enables every family and the master, never the programmable hotstrings", function()
		local world = { programmable = { "user" } }
		with_owner(world, function(owner, path, directory)
			local commands, original = {}, Shell.run
			Shell.run = function(command) commands[#commands + 1] = command; return true end
			local ok, committed, detail = pcall(owner.apply, true)
			Shell.run = original
			helpers.assert_true(ok, tostring(committed))
			helpers.assert_eq({ committed, detail }, { true })
			local dynamic = dynamic_of(path)
			helpers.assert_eq(dynamic.enabled, true)
			helpers.assert_eq(dynamic.note, "keep")
			for _, id in ipairs(World.FAMILIES) do helpers.assert_eq(dynamic[id].enabled, true, id) end
			helpers.assert_eq(dynamic.user_code, nil)
			local touched = {}
			for _, leaf in ipairs(World.owned_paths()) do
				if not leaf:find("user_code", 1, true) then touched[leaf] = true end
			end
			local adopt = World.first(world, "adopt")
			helpers.assert_eq(adopt[3].hotstrings.dynamic.date_fr.enabled, true)
			helpers.assert_eq(adopt[4], touched)
			helpers.assert_eq(World.first(world, "refresh"), { "refresh", world.programmable })
			helpers.assert_eq(World.count(world, "reload"), 1)
			helpers.assert_eq(commands, { SystemCommands.path("mkdir") .. " -p " .. Shell.quote(directory) .. " 2>/dev/null" })
			helpers.assert_eq(World.read(directory .. "/backup.toml"), SOURCE)
			helpers.assert_eq(owner.pending(), false)
			helpers.assert_eq(World.count(world, "config.release"), 1)
			helpers.assert_eq(World.count(world, "preferences.release"), 1)
		end)
	end)

	helpers.it("disables by removing the leaves that would only repeat the default", function()
		with_owner({}, function(owner, path)
			helpers.assert_eq(owner.apply(false), true)
			local dynamic = dynamic_of(path)
			helpers.assert_eq(dynamic.enabled, nil)
			helpers.assert_eq(dynamic.date and dynamic.date.enabled, nil)
			helpers.assert_eq(dynamic.note, "keep")
		end)
	end)

	helpers.it("creates the configuration file when there is none", function()
		with_owner({}, function(owner, path)
			helpers.assert_eq(owner.apply(true), true)
			helpers.assert_eq(dynamic_of(path).date.enabled, true)
		end, false)
	end)

	helpers.it("refuses an unreadable configuration before anything runs", function()
		World.in_folder(function(directory)
			local world = {}
			local config, preferences, dynamic = World.owners(world)
			local owner = Scope.new({ path = directory, backup_path = directory .. "/backup.toml",
				config = config, preferences = preferences, dynamic = dynamic })
			local _, _, expected = require("core.text.engine.toml_codec.writer").read_classified(directory)
			helpers.assert_eq({ owner.apply(true) }, { false, tostring(expected) })
			helpers.assert_eq(World.count(world, "adopt"), 0)
		end)
	end)
end)

helpers.describe("dynamic bulk selection refusals", function()
	helpers.it("takes only a boolean posture, before taking any lease", function()
		local world = {}
		with_owner(world, function(owner)
			helpers.assert_eq({ owner.apply("yes") }, { false, "invalid dynamic bulk posture" })
			helpers.assert_eq({ owner.apply(nil) }, { false, "invalid dynamic bulk posture" })
			helpers.assert_eq(world.calls, {})
		end)
	end)

	helpers.it("refuses while either owner is taken, and returns the lease it got", function()
		for _, case in ipairs({ { switch = "config_free", released = 0 }, { switch = "preferences_free", released = 1 } }) do
			local world = { [case.switch] = false }
			with_owner(world, function(owner, path)
				helpers.assert_eq({ owner.apply(true) }, { false, "hotstring configuration is already owned" })
				helpers.assert_eq({ owner.revert() }, { false, "hotstring configuration is already owned" })
				helpers.assert_eq(World.count(world, "config.release"), case.released * 2)
				helpers.assert_eq(World.count(world, "preferences.release"), 0)
				helpers.assert_eq(World.read(path), SOURCE)
			end)
		end
	end)

	helpers.it("refuses a runtime that does not acknowledge the selection, and restores it", function()
		for _, case in ipairs({ { adopted = false }, { adopted = "yes" }, { refreshed = false }, { reloaded = false },
			{ reloaded = 1 } }) do
			local world = {}
			for key, value in pairs(case) do world[key] = value end
			with_owner(world, function(owner, path)
				local committed, detail = owner.apply(true)
				helpers.assert_eq(committed, false)
				helpers.assert_eq(detail, "runtime application refused")
				helpers.assert_eq(World.read(path), SOURCE)
				helpers.assert_eq(owner.pending(), false)
				helpers.assert_eq(World.count(world, "config.restore"), 1)
				helpers.assert_eq(World.count(world, "config.release"), 1)
			end)
		end
	end)

	helpers.it("refuses a configuration folder that cannot be made", function()
		for _, answer in ipairs({ false, "made" }) do
			with_owner({}, function(owner, path)
				local original = Shell.run
				Shell.run = function() return answer end
				local ok, committed = pcall(owner.apply, true)
				Shell.run = original
				helpers.assert_true(ok, tostring(committed))
				helpers.assert_eq(committed, false, tostring(answer))
				helpers.assert_eq(World.read(path), SOURCE)
			end)
		end
	end)

	helpers.it("changes nothing when an owner cannot be captured", function()
		for _, case in ipairs({ { config_snapshot = false }, { preferences_snapshot = false },
			{ activation = 0.5 } }) do
			local world = {}
			for key, value in pairs(case) do world[key] = value end
			with_owner(world, function(owner)
				helpers.assert_eq({ owner.apply(true) }, { false, "runtime snapshot was not acknowledged" })
				helpers.assert_eq(World.count(world, "adopt"), 0)
			end)
		end
	end)

	helpers.it("works with a runtime that has no programmable hotstrings", function()
		for _, world in ipairs({ { no_user_code = true }, { activation = 0.5, programmable = { "u" } } }) do
			with_owner(world, function(owner)
				helpers.assert_eq(owner.apply(true), true)
			end)
		end
	end)
end)

helpers.describe("dynamic bulk selection restoration", function()
	helpers.it("names a family or a master nobody owns", function()
		local function without(path)
			local paths = {}
			for _, owned in ipairs(World.owned_paths()) do if owned ~= path then paths[#paths + 1] = owned end end
			return paths
		end
		for leaf, message in pairs({ ["hotstrings.dynamic.date.enabled"] = ": dynamic family has no preference owner",
			["hotstrings.dynamic.enabled"] = ": dynamic selection has no preference owner" }) do
			with_owner({ paths = without(leaf) }, function(owner, path)
				local committed, detail = owner.apply(true)
				helpers.assert_eq(committed, false)
				helpers.assert_contains(detail, message)
				helpers.assert_eq(World.read(path), SOURCE)
			end)
		end
	end)

	helpers.it("keeps its leases while the runtime cannot be restored", function()
		local refusals = {
			{ programmable = { "u" }, programmable_current = false },
			{ preferences_restored = false },
			{ restored_refresh = false, restored_reason = "programmable-refused" },
			{ restored_refresh = false, restored_reason = "builtin-unavailable", rules = 3 },
			{ enabled_after = false },
			{ config_restored = "yes" },
		}
		for index, case in ipairs(refusals) do
			local world = { adopted = false }
			for key, value in pairs(case) do world[key] = value end
			with_owner(world, function(owner)
				if case.enabled_after == false then
					local answers = { true, false, false, false }
					world.enabled = nil
					setmetatable(world, { __index = function(_, key)
						if key == "enabled" then return table.remove(answers, 1) end
					end })
				end
				helpers.assert_eq(owner.apply(true), false, "case " .. index)
				helpers.assert_eq(owner.pending(), true, "case " .. index)
				helpers.assert_eq(World.count(world, "config.release"), 0, "case " .. index)
				helpers.assert_eq({ owner.apply(true) }, { false, "hotstring configuration is already owned" })
				helpers.assert_eq(World.count(world, "config.acquire"), 1)
				helpers.assert_eq(owner.retry_restore(), false)
				helpers.assert_eq(World.count(world, "config.release"), 0)
				for _, key in ipairs({ "programmable_current", "preferences_restored", "restored_refresh", "config_restored" }) do
					world[key] = nil
				end
				setmetatable(world, nil)
				world.enabled = true
				helpers.assert_eq(owner.retry_restore(), true, "case " .. index)
				helpers.assert_eq(owner.pending(), false)
				helpers.assert_eq(World.count(world, "config.release"), 1)
				helpers.assert_eq(World.count(world, "preferences.release"), 1)
				helpers.assert_eq(owner.retry_restore(), true)
				helpers.assert_eq(World.count(world, "config.release"), 1, "no lease is returned twice")
			end)
		end
	end)

	helpers.it("restores a runtime that had no rules to load", function()
		local world = { adopted = false, programmable = { "u" }, restored_refresh = false,
			restored_reason = "builtin-unavailable", rules = 0, enabled = false }
		with_owner(world, function(owner)
			helpers.assert_eq(owner.apply(true), false)
			helpers.assert_eq(owner.pending(), false)
			helpers.assert_eq(World.first(world, "current")[2], world.programmable)
			helpers.assert_eq(World.first(world, "preferences.restore")[3], { "preferences" })
			helpers.assert_eq(World.first(world, "refresh"), { "refresh", world.programmable, true })
			helpers.assert_eq(World.first(world, "config.restore")[3], { "config" })
		end)
	end)
end)

helpers.describe("dynamic bulk selection undo and leases", function()
	helpers.it("undoes the last selection, once", function()
		local world = {}
		with_owner(world, function(owner, path)
			helpers.assert_eq(owner.apply(true), true)
			helpers.assert_eq({ owner.revert() }, { true })
			helpers.assert_eq(World.read(path), SOURCE)
			helpers.assert_eq(World.count(world, "config.release"), 2)
			helpers.assert_eq({ owner.revert() }, { false, "no committed publication to revert" })
			helpers.assert_eq(World.count(world, "config.release"), 3)
		end)
	end)

	helpers.it("keeps the leases of an undo that could not finish", function()
		local world = {}
		with_owner(world, function(owner)
			owner.apply(true)
			world.preferences_restored = false
			helpers.assert_eq(owner.revert(), false)
			helpers.assert_eq(World.count(world, "config.release"), 1)
			world.preferences_restored = true
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq(World.count(world, "config.release"), 2)
		end)
	end)

	helpers.it("forgets the undo once released", function()
		with_owner({}, function(owner)
			owner.apply(true)
			owner.release()
			helpers.assert_eq({ owner.revert() }, { false, "no committed publication to revert" })
		end)
	end)

	helpers.it("fails loudly when a lease cannot be returned", function()
		for _, switch in ipairs({ "config_releases", "preferences_releases" }) do
			with_owner({ [switch] = false }, function(owner)
				local ok, failure = pcall(owner.apply, true)
				helpers.assert_eq(ok, false, switch)
				helpers.assert_contains(failure, ": dynamic bulk ownership release refused")
			end)
		end
	end)
end)
