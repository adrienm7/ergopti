--- tests/unit/hotstrings/engine/catalogue/test_scope_magic_owner.lua

--- ==============================================================================
--- MODULE: Hotstrings Magic-Key Transaction (Linux)
--- DESCRIPTION:
--- The rows the single-key transaction accepts, the acknowledgements its
--- publication needs and those its inverse needs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.scope_world")

local CONFIG = '[hotstrings]\ntrigger_char = "§"\n'

local function magic(w, extra)
	w.disk[w.config_path], w.trigger = CONFIG, "§"
	local options = { path = w.config_path, backup_path = w.config_path .. ".bak", files = w.files,
		config = w.owners.Config, preferences = w.owners.Preferences, magic_key = w.owners.MagicKey,
		reload = function() return w.reload_refused ~= true end }
	for key, value in pairs(extra or {}) do options[key] = value end
	return w.Scope.new_magic(options)
end

local function row(fields)
	local result = { section = "hotstrings", key = "trigger_char", value = "◆" }
	for key, value in pairs(fields or {}) do result[key] = value end
	return result
end

local function apply(owner)
	return owner.apply_updates({ row() })
end

helpers.describe("magic-key transaction: rows", function()
	for label, fields in pairs({ section = { section = "other" }, key = { key = "other" },
		value = { value = "x" } }) do
		helpers.it("refuses a row with a foreign " .. label, function()
			World.run(function(w)
				helpers.assert_eq(magic(w).apply_updates({ row(fields) }), false)
				helpers.assert_eq(w.disk[w.config_path], CONFIG)
				helpers.assert_eq(World.called(w, "Preferences.adopt"), 0)
			end)
		end)
	end

	helpers.it("accepts a removal of the key", function()
		World.run(function(w)
			local ok, detail = magic(w).apply_updates({ { section = "hotstrings", key = "trigger_char", delete = true } })
			helpers.assert_eq(ok, true, tostring(detail))
			helpers.assert_nil(w.disk[w.config_path]:find("trigger_char", 1, true))
		end)
	end)
end)

helpers.describe("magic-key transaction: publication", function()
	for _, port in ipairs({ "Preferences.adopt", "Config.set_magic_key", "Dynamic.init" }) do
		helpers.it("publishes nothing when " .. port .. " refuses", function()
			World.run(function(w)
				local owner = magic(w, { dynamic = World.dynamic(w) })
				w.on[port] = function() w.refuse[port] = World.called(w, port) == 1 end
				helpers.assert_eq(apply(owner), false)
				helpers.assert_eq(w.disk[w.config_path], CONFIG)
				helpers.assert_eq(owner.pending(), false)
			end)
		end)
	end

	for _, missing in ipairs({ "config_snapshot", "preferences_snapshot" }) do
		helpers.it("changes nothing without the " .. missing, function()
			World.run(function(w)
				local owner = magic(w)
				w[missing] = nil
				helpers.assert_eq(apply(owner), false)
				helpers.assert_eq(World.called(w, "Preferences.adopt"), 0)
			end)
		end)
	end

	helpers.it("refuses a running user program it cannot snapshot, and no other missing snapshot", function()
		World.run(function(w)
			local dynamic = World.dynamic(w)
			dynamic.user_code_scope_snapshot = function() return nil end
			dynamic.user_code_time_activation = function() return 1 end
			local owner = magic(w, { dynamic = dynamic })
			helpers.assert_eq(apply(owner), false)
			helpers.assert_eq(World.called(w, "Preferences.adopt"), 0)
			dynamic.user_code_time_activation = function() return nil end
			helpers.assert_eq(apply(owner), true)
		end)
	end)

end)

helpers.describe("magic-key transaction: dynamic refresh and folder", function()
	for _, case in ipairs({
		{ reason = "builtin-unavailable", rules = 0, commits = true },
		{ reason = "builtin-unavailable", rules = 1, commits = false },
		{ reason = "refresh-refused", rules = 0, commits = false },
	}) do
		local label = case.reason .. " " .. case.rules
		helpers.it("accepts a refused refresh only with no builtin rule: " .. label, function()
			World.run(function(w)
				local owner = magic(w, { dynamic = World.dynamic(w) })
				w.refresh_reason, w.rules = case.reason, case.rules
				w.on["Dynamic.refresh"] = function(_, inverse) w.refuse["Dynamic.refresh"] = not inverse end
				helpers.assert_eq(apply(owner), case.commits)
			end)
		end)

		helpers.it("settles a refused inverse refresh only with no builtin rule: " .. label, function()
			World.run(function(w)
				local owner = magic(w, { dynamic = World.dynamic(w) })
				w.reload_refused, w.refresh_reason, w.rules = true, case.reason, case.rules
				w.on["Dynamic.refresh"] = function(_, inverse) w.refuse["Dynamic.refresh"] = inverse == true end
				helpers.assert_eq(apply(owner), false)
				helpers.assert_eq(owner.pending(), not case.commits)
			end)
		end)
	end

	helpers.it("fails quietly on stderr when the configuration folder cannot be made", function()
		World.run(function(w)
			local Shell = require("core.process.adapters.shell_runner")
			local run, errors = Shell.run, w.directory .. "/stderr"
			World.write(w.directory .. "/blocker", "a file, not a folder")
			w.config_path = w.directory .. "/blocker/config.toml"
			local owner = magic(w)
			Shell.run = function(command)
				local status = os.execute("{ " .. command .. " ; } 2>>'" .. errors .. "'")
				return status == 0 or status == true
			end
			local ok, committed = pcall(apply, owner)
			Shell.run = run
			helpers.assert_true(ok, tostring(committed))
			helpers.assert_eq(committed, false)
			helpers.assert_eq(World.read(errors), "")
		end)
	end)
end)

helpers.describe("magic-key transaction: inverse", function()
	helpers.it("asks the dynamic engine for an inverse refresh and the previous key", function()
		World.run(function(w)
			local owner = magic(w, { dynamic = World.dynamic(w) })
			w.reload_refused = true
			helpers.assert_eq(apply(owner), false)
			local count, args = World.called(w, "Dynamic.refresh")
			helpers.assert_eq(count, 2)
			helpers.assert_eq(args[2], true)
			local _, init = World.called(w, "Dynamic.init")
			helpers.assert_eq(init[1], "§")
			helpers.assert_eq(owner.pending(), false)
		end)
	end)

	for _, port in ipairs({ "Preferences.restore", "Dynamic.init" }) do
		helpers.it("stays pending while " .. port .. " refuses the inverse, then settles", function()
			World.run(function(w)
				local owner = magic(w, { dynamic = World.dynamic(w), reload = function()
					w.refuse[port] = true
					return false
				end })
				helpers.assert_eq(apply(owner), false)
				helpers.assert_eq(owner.pending(), true)
				w.refuse[port] = nil
				helpers.assert_eq(owner.retry_restore(), true)
				helpers.assert_eq(owner.pending(), false)
			end)
		end)
	end

	helpers.it("keeps the inverse while the user program it saved is no longer current", function()
		World.run(function(w)
			local dynamic = World.dynamic(w)
			local current = false
			dynamic.user_code_scope_snapshot = function() return {} end
			dynamic.user_code_scope_current = function() return current end
			local owner = magic(w, { dynamic = dynamic })
			w.reload_refused = true
			helpers.assert_eq(apply(owner), false)
			helpers.assert_eq(owner.pending(), true)
			helpers.assert_eq(World.called(w, "Preferences.restore"), 0)
			current = true
			helpers.assert_eq(owner.retry_restore(), true)
		end)
	end)
end)
