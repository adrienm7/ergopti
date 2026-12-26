--- tests/unit/hotstrings/engine/catalogue/test_scope_runtime.lua

--- ==============================================================================
--- MODULE: Hotstrings Scope Runtime and Inverse (Linux)
--- DESCRIPTION:
--- Refuses one acknowledgement at a time while the scope adopts, publishes or
--- restores, and reads whether it committed, what it left on disk and whether
--- the inverse is still owed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.scope_world")

local CONFIG = '[other]\nvalue = 1\n'
local OVERRIDES = '[rolls]\ndelay_offset = 2\n'

--- A scope over an existing configuration and override file.
local function prepared(w, extra)
	w.disk[w.config_path] = CONFIG
	World.write(w.override_path, OVERRIDES)
	return w.new(extra)
end

local function assert_refused(w, scope)
	helpers.assert_eq(scope.apply("clear"), false)
	helpers.assert_eq(w.disk[w.config_path], CONFIG)
	helpers.assert_eq(World.read(w.override_path), OVERRIDES)
end

local function assert_committed(scope)
	local ok, detail = scope.apply("clear")
	helpers.assert_eq(ok, true, tostring(detail))
end

helpers.describe("hotstrings scope: adoption refusals", function()
	for _, port in ipairs({ "Preferences.adopt", "RepeatKey.adopt_configuration",
		"WordReset.adopt_configuration", "Terminators.adopt_configuration", "Config.apply_configuration" }) do
		helpers.it("commits nothing when " .. port .. " refuses", function()
			World.run(function(w)
				local scope = prepared(w)
				w.refuse[port] = true
				assert_refused(w, scope)
				helpers.assert_eq(scope.pending(), false)
			end)
		end)
	end

	helpers.it("renames the catalogue key only when the key changes, and needs its acknowledgement", function()
		World.run(function(w)
			assert_committed(prepared(w))
			helpers.assert_eq(World.called(w, "Config.set_magic_key"), 0)
		end)
		World.run(function(w)
			local scope = prepared(w)
			w.next_trigger = "§"
			assert_committed(scope)
			local count, args = World.called(w, "Config.set_magic_key")
			helpers.assert_eq(count, 1)
			helpers.assert_eq(args[1], "§")
		end)
		World.run(function(w)
			local scope = prepared(w)
			w.next_trigger, w.refuse["Config.set_magic_key"] = "§", true
			assert_refused(w, scope)
		end)
	end)

	helpers.it("needs every preview switch to be applied", function()
		World.run(function(w)
			local scope = prepared(w, { preview = {} })
			w.refuse["PreviewSettings.apply"] = true
			assert_refused(w, scope)
		end)
	end)

	for _, missing in ipairs({ "config_snapshot", "preferences_snapshot" }) do
		helpers.it("changes nothing without the " .. missing, function()
			World.run(function(w)
				local scope = prepared(w)
				w[missing] = nil
				local ok, detail = scope.apply("clear")
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(detail):find("snapshot was not acknowledged", 1, true) ~= nil, tostring(detail))
				helpers.assert_eq(World.called(w, "Preferences.adopt"), 0)
			end)
		end)
	end
end)

helpers.describe("hotstrings scope: dynamic engine", function()
	helpers.it("works without one, both ways", function()
		World.run(function(w)
			local scope = prepared(w)
			w.next_trigger = "§"
			w.refuse["Config.apply_configuration"] = true
			assert_refused(w, scope)
			helpers.assert_eq(scope.pending(), false)
		end)
	end)

	helpers.it("refuses a running user program it cannot snapshot, and no other missing snapshot", function()
		World.run(function(w)
			local dynamic = World.dynamic(w)
			dynamic.user_code_scope_snapshot = function() return nil end
			dynamic.user_code_time_activation = function() return 1 end
			local scope = prepared(w, { dynamic = dynamic })
			assert_refused(w, scope)
			helpers.assert_eq(World.called(w, "Preferences.adopt"), 0)
			dynamic.user_code_time_activation = function() return nil end
			assert_committed(scope)
		end)
	end)

	for _, case in ipairs({
		{ reason = "builtin-unavailable", rules = 0, commits = true },
		{ reason = "builtin-unavailable", rules = 1, commits = false },
		{ reason = "refresh-refused", rules = 0, commits = false },
	}) do
		helpers.it("accepts a refused refresh only with no builtin rule: " .. case.reason .. " " .. case.rules, function()
			World.run(function(w)
				local scope = prepared(w, { dynamic = World.dynamic(w) })
				w.refresh_reason, w.rules = case.reason, case.rules
				w.on["Dynamic.refresh"] = function(_, inverse) w.refuse["Dynamic.refresh"] = not inverse end
				helpers.assert_eq(scope.apply("clear"), case.commits)
			end)
		end)
	end

end)

helpers.describe("hotstrings scope: dynamic engine inverse", function()
	helpers.it("leaves the engine's key alone when the inverse finds it unchanged", function()
		World.run(function(w)
			local dynamic = World.dynamic(w)
			dynamic.get_trigger_char = function() return "★" end
			local scope = prepared(w, { dynamic = dynamic })
			w.next_trigger, w.refuse["Config.apply_configuration"] = "§", true
			assert_refused(w, scope)
			local count, args = World.called(w, "Dynamic.init")
			helpers.assert_eq(count, 1)
			helpers.assert_eq(args[1], "§")
			helpers.assert_eq(scope.pending(), false)
		end)
	end)

	for _, reports_key in ipairs({ true, false }) do
		helpers.it("puts the previous key back in the engine, reporting key: " .. tostring(reports_key), function()
			World.run(function(w)
				local dynamic = World.dynamic(w)
				if reports_key then dynamic.get_trigger_char = function() return "§" end end
				local scope = prepared(w, { dynamic = dynamic })
				w.next_trigger, w.refuse["Config.apply_configuration"] = "§", true
				assert_refused(w, scope)
				local count, args = World.called(w, "Dynamic.init")
				helpers.assert_eq(count, 2)
				helpers.assert_eq(args[1], "★")
				helpers.assert_eq(scope.pending(), false)
			end)
		end)
	end

	helpers.it("keeps the inverse while the user program it saved is no longer current", function()
		World.run(function(w)
			local dynamic = World.dynamic(w)
			local current = false
			dynamic.user_code_scope_snapshot = function() return {} end
			dynamic.user_code_scope_current = function() return current end
			local scope = prepared(w, { dynamic = dynamic })
			w.refuse["Config.apply_configuration"] = true
			assert_refused(w, scope)
			helpers.assert_eq(scope.pending(), true)
			helpers.assert_eq(World.called(w, "Preferences.restore"), 0)
			current = true
			helpers.assert_eq(scope.retry_restore(), true)
			helpers.assert_eq(scope.pending(), false)
		end)
	end)
end)

helpers.describe("hotstrings scope: retained inverse", function()
	for _, port in ipairs({ "Preferences.restore", "RepeatKey.restore_configuration",
		"WordReset.restore_configuration", "Terminators.restore_configuration", "Config.restore_configuration" }) do
		helpers.it("stays pending while " .. port .. " refuses, then settles", function()
			World.run(function(w)
				local scope = prepared(w)
				w.refuse["Config.apply_configuration"], w.refuse[port] = true, true
				assert_refused(w, scope)
				helpers.assert_eq(scope.pending(), true)
				helpers.assert_eq(scope.retry_restore(), false)
				w.refuse[port] = nil
				helpers.assert_eq(scope.retry_restore(), true)
				helpers.assert_eq(scope.pending(), false)
			end)
		end)
	end

	helpers.it("removes the override file it created when config.toml is then refused", function()
		World.run(function(w)
			local scope = w.new()
			w.refuse["publish:" .. w.config_path] = true
			local created
			w.on["Config.apply_configuration"] = function() created = true end
			helpers.assert_eq(scope.apply("recommended"), false)
			helpers.assert_true(created, "the publication step was reached")
			helpers.assert_nil(World.read(w.override_path))
			helpers.assert_eq(scope.pending(), false)
		end)
	end)
end)

helpers.describe("hotstrings scope: override publication", function()
	helpers.it("adopts nothing and says why when the override backup is refused", function()
		World.run(function(w)
			local scope = prepared(w)
			World.write(w.override_path .. ".bak", "someone else's backup")
			assert_refused(w, scope)
			helpers.assert_eq(World.called(w, "Preferences.adopt"), 0)
			local message = World.logged(w, "error")
			helpers.assert_true(message ~= nil and message:find("^Override backup refused: backup refused") ~= nil,
				tostring(message))
		end)
	end)

	helpers.it("keeps another writer's override file and says why", function()
		World.run(function(w)
			local scope = prepared(w)
			w.on["Config.apply_configuration"] = function() World.write(w.override_path, "[other]\ndelay = 1\n") end
			helpers.assert_eq(scope.apply("clear"), false)
			helpers.assert_eq(World.read(w.override_path), "[other]\ndelay = 1\n")
			helpers.assert_eq(w.disk[w.config_path], CONFIG)
			local message = World.logged(w, "error")
			helpers.assert_true(message ~= nil and message:find("^Override publication refused: ") ~= nil, tostring(message))
		end)
	end)

	helpers.it("fails when the configuration folder cannot be made, without printing on stderr", function()
		World.run(function(w)
			local Shell = require("core.process.adapters.shell_runner")
			local run, errors = Shell.run, w.directory .. "/stderr"
			World.write(w.directory .. "/blocker", "a file, not a folder")
			w.config_path = w.directory .. "/blocker/config.toml"
			local scope = prepared(w)
			Shell.run = function(command)
				local status = os.execute("{ " .. command .. " ; } 2>>'" .. errors .. "'")
				return status == 0 or status == true
			end
			local ok, err = pcall(assert_refused, w, scope)
			Shell.run = run
			if not ok then error(err, 0) end
			helpers.assert_eq(World.read(errors), "")
		end)
	end)
end)
