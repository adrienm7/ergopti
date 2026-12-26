--- tests/unit/keyboard/tap_hold/manager/test_manager_captures.lua

--- ==============================================================================
--- MODULE: What An Editor Or A Native Action Captured Stays True Of (Linux)
--- DESCRIPTION:
--- A menu editor, a native tap action and the collision inventory each capture
--- what runs. Their guard answers true only while nothing of it changed: the
--- files, the switches, the pause and the engine.
--- ==============================================================================

package.loaded["tests.support.keyboard.engine.tap_hold_manager_fixture"] = nil
local Fixture = require("tests.support.keyboard.engine.tap_hold_manager_fixture")
local helpers, write, manager = Fixture.helpers, Fixture.write, Fixture.manager
local Config = require("tests.support.keyboard.tap_hold_fixture")

local PRESET = "[tap_hold]\nenabled = true\ninherit_defaults = true\n"

--- Runs `body` with a manager of its own, then removes what it wrote.
local function session(text, body)
	local Manager, hook, actions, path = manager(text or PRESET)
	local Files = require("core.fs.adapters.file_system")
	local read = Files.read_with_status
	local ok, why = pcall(body, Manager, path, hook, actions)
	Files.read_with_status = read
	package.loaded["tap_hold.engine.manager"] = Manager
	Manager._reset_for_test()
	os.remove(path)
	os.remove(Config.config_path(path))
	if not ok then error(why, 0) end
end

--- Appends a line to a file, as another program saving it would.
local function append(path, line)
	local file = assert(io.open(path, "a"))
	assert(file:write(line))
	assert(file:close())
end

--- Makes one path read with another status.
local function answering(path_of, status)
	local Files = require("core.fs.adapters.file_system")
	local read = Files.read_with_status
	Files.read_with_status = function(path)
		local text, own = read(path)
		if path == path_of then return text, status end
		return text, own
	end
end

-- A native action reads its files through whichever port is current: replacing
-- the port alone changes nothing for it.
local PORT_REPLACED = "another reader replaces the file port"

-- Each of these retires whatever was captured before it.
local CHANGES = {
	{ "the user file is saved again", function(_, path) append(path, "# saved\n") end },
	{ "config.toml is saved again", function(_, path) append(Config.config_path(path), "# saved\n") end },
	{ "the user file is removed", function(_, path) os.remove(path) end },
	{ "the daemon pauses", function(m) m.set_paused(true) end },
	{ "the daemon pauses and resumes", function(m) m.set_paused(true); m.set_paused(false) end },
	{ "the configuration is read again", function(m) assert(m.reload()) end },
	{ "the feature is switched off", function(m) assert(m.set_enabled(false)) end },
	{ "a game takes the focus", function(m) m.set_game(true) end },
	{ PORT_REPLACED, function()
		local Files = require("core.fs.adapters.file_system")
		local read = Files.read_with_status
		Files.read_with_status = function(path) return read(path) end
	end },
	{ "the manager is stopped", function(m) m._reset_for_test() end },
}

local function editor_cases()
	helpers.it("holds an editor's capture until anything it saw changes", function()
		for _, change in ipairs(CHANGES) do
			session(nil, function(Manager, path)
				local current = assert(Manager.capture_configuration_edit(), change[1])
				helpers.assert_eq(current(), true, change[1])
				change[2](Manager, path)
				helpers.assert_eq(current() == true, false, change[1])
			end)
		end
	end)

	helpers.it("retires an editor whose configuration was altered in memory", function()
		for _, table_of in ipairs({ "keys", "catalog" }) do
			session(nil, function(Manager)
				local current = assert(Manager.capture_configuration_edit())
				local own = table_of == "keys" and Manager.keys() or Manager.key_catalog() and Manager.configuration_snapshot().loaded.catalog
				own.invented = { enabled = true }
				helpers.assert_eq(current(), false, table_of)
			end)
		end
		for _, field in ipairs({ "enabled", "lone_tap_max_ms", "one_shot_timeout_ms" }) do
			session(nil, function(Manager)
				local current = assert(Manager.capture_configuration_edit())
				local loaded = Manager.configuration_snapshot().loaded
				if field == "enabled" then loaded[field] = false else loaded[field] = loaded[field] + 1 end
				helpers.assert_eq(current(), false, field)
			end)
		end
	end)

	helpers.it("lets a paused or switched off feature be edited", function()
		session(nil, function(Manager)
			Manager.set_paused(true)
			helpers.assert_eq(assert(Manager.capture_configuration_edit())(), true)
			Manager.set_paused(false)
			assert(Manager.set_enabled(false))
			helpers.assert_eq(assert(Manager.capture_configuration_edit())(), true)
		end)
	end)

	helpers.it("gives no editor over a file it could not read", function()
		for _, refused in ipairs({ { "user", "error" }, { "config", "error" }, { "defaults", "error" },
			{ "defaults", "absent" } }) do
			session(nil, function(Manager, path)
				local of = { user = path, config = Config.config_path(path), defaults = Fixture.DEFAULTS }
				answering(of[refused[1]], refused[2])
				helpers.assert_nil(Manager.capture_configuration_edit(), refused[1] .. " " .. refused[2])
			end)
		end
	end)
end

local function action_cases()
	helpers.it("guards a key's native tap until anything it saw changes", function()
		for _, change in ipairs(CHANGES) do
			if change[1] ~= PORT_REPLACED then session(nil, function(Manager, path)
				local action = assert(Manager.get_tap_action("caps_lock"))
				local guard, source = Manager.capture_tap_action("tap_hold__caps_lock", action)
				helpers.assert_eq({ guard and guard(), source }, { true, path }, change[1])
				change[2](Manager, path)
				helpers.assert_eq(guard() == true, false, change[1])
			end) end
		end
	end)

	helpers.it("guards only the action that key really has", function()
		session(nil, function(Manager, path)
			local action = assert(Manager.get_tap_action("caps_lock"))
			for _, asked in ipairs({ { nil, action }, { "caps_lock", action }, { "tap_hold__caps_lock", "" },
				{ "tap_hold__caps_lock", action .. "x" }, { "tap_hold__nowhere", action }, { "tap_hold__caps_lock", 3 } }) do
				helpers.assert_nil(Manager.capture_tap_action(asked[1], asked[2]), tostring(asked[1]))
			end
			for _, of in ipairs({ path, Config.config_path(path), Fixture.DEFAULTS }) do
				local Files = require("core.fs.adapters.file_system")
				local read = Files.read_with_status
				answering(of, "error")
				helpers.assert_nil(Manager.capture_tap_action("tap_hold__caps_lock", action), of)
				Files.read_with_status = read
			end
			write(path, "[tap_hold]\nenabled = true\ninherit_defaults = false\n")
			helpers.assert_nil(Manager.capture_tap_action("tap_hold__caps_lock", action),
				"the file no longer describes what runs")
		end)
	end)
end

local function inventory_cases()
	helpers.it("reserves each held key's prefix and says from which file", function()
		session(nil, function(Manager, path)
			local frame = assert(Manager.capture_collision_inventory())
			local caps
			for _, claim in ipairs(frame.claims) do
				if claim.binding == "tap_hold__caps_lock" then caps = claim end
			end
			helpers.assert_eq(caps, { kind = "prefix", binding = "tap_hold__caps_lock", codes = { 58 },
				unmodified_only = true })
			helpers.assert_eq({ frame.path, frame.status, frame.current(), frame.sealed() }, { path, "ok", true, true })
		end)
	end)

	helpers.it("retires the inventory when anything it saw changes", function()
		for _, change in ipairs(CHANGES) do
			session(nil, function(Manager, path)
				local frame = assert(Manager.capture_collision_inventory(), change[1])
				change[2](Manager, path)
				helpers.assert_eq(frame.current() == true, false, change[1])
			end)
		end
	end)

	helpers.it("gives no inventory over a file it could not read", function()
		for _, refused in ipairs({ "user", "config", "defaults" }) do
			session(nil, function(Manager, path)
				local of = { user = path, config = Config.config_path(path), defaults = Fixture.DEFAULTS }
				answering(of[refused], "error")
				helpers.assert_nil(Manager.capture_collision_inventory(), refused)
			end)
		end
	end)
end

helpers.describe("tap-hold manager: an editor's capture (manager-captures)", editor_cases)
helpers.describe("tap-hold manager: a native action's guard (manager-captures)", action_cases)
helpers.describe("tap-hold manager: the collision inventory (manager-captures)", inventory_cases)
