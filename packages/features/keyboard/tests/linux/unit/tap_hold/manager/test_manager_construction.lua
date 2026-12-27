--- tests/unit/keyboard/tap_hold/manager/test_manager_construction.lua

--- ==============================================================================
--- MODULE: What The Tap-Hold Manager Builds From The Files (Linux)
--- DESCRIPTION:
--- The files become an engine: the delays in milliseconds, the results of a
--- one-shot Shift, the actions a tap may run. A file it cannot use keeps the
--- configuration in force and says which one it is.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.tap_hold.manager.manager_ports_world")

local LOG = "tap_hold.engine.manager"
local ONLY = "[tap_hold]\nenabled = true\ninherit_defaults = false\n"
local RESULTS = "tap_hold/data/one_shot_shift.json"

--- Answers another path for one shared file while `body` runs.
local function sharing(relative, path, body)
	local Paths = require("core.fs.engine.paths")
	local shared = Paths.shared
	Paths.shared = function(name) return name == relative and path or shared(name) end
	local ok, why = pcall(body)
	Paths.shared = shared
	if not ok then error(why, 0) end
end

--- Runs `body` with a file holding `text`.
local function with_file(text, body)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
	local ok, why = pcall(body, path)
	os.remove(path)
	if not ok then error(why, 0) end
end

--- The last thing the manager said.
local function last(said) return said[#said] end

local function ends(text, tail) return text:sub(-#tail) == tail end

local function delay_cases()
	helpers.it("hands the pair engine each key's delay in whole milliseconds, its own or the shared one", function()
		World.session({ tap_hold_text = "[tap_hold]\nenabled = true\ninherit_defaults = false\ntime_activation_seconds = 0.7\n"
			.. "[tap_hold.keys.caps_lock]\ntap_action = \"enter\"\ntime_activation_seconds = 0.6004\n" }, function(_, world)
			local thresholds = world.pair.options.thresholds
			helpers.assert_eq({ thresholds.caps_lock, thresholds.tab, thresholds.escape }, { 600, 700, 700 })
		end)
	end)

	helpers.it("counts the keys in use in the log, and says whether the feature is on", function()
		local text = ONLY .. '[tap_hold.keys.tab]\ntap_action = "enter"\n[tap_hold.keys.escape]\ntap_action = "enter"\n'
			.. '[tap_hold.keys.caps_lock]\nenabled = false\n'
		for _, case in ipairs({ { text, "2 key(s), feature on" }, { ONLY, "0 key(s), feature on" },
			{ (text:gsub("enabled = true", "enabled = false", 1)), "2 key(s), feature off" } }) do
			World.session({ tap_hold_text = case[1] }, function(s)
				World.listening(LOG, function(said)
					helpers.assert_eq(s.manager.reload(), true)
					helpers.assert_eq(said, { "info Tap-holds loaded: " .. case[2] .. "." })
				end)
			end)
		end
	end)
end

local function result_cases()
	helpers.it("reads what a one-shot Shift types from the shared table", function()
		with_file('{"results":[{"char":"a","result":"Z"}],"magic_key_result":"M"}', function(path)
			World.session({}, function(s, world)
				sharing(RESULTS, path, function() helpers.assert_eq(s.manager.reload(), true) end)
				local magic = require("hotstrings.engine.magic_key").get()
				local answer = world.engine_options.one_shot_result
				helpers.assert_eq({ answer("a"), answer(magic), answer("b") }, { "Z", "M", nil })
			end)
		end)
	end)

	helpers.it("names a one-shot table it cannot use and keeps what runs", function()
		local head = "error Tap-hold reload failed, the previous configuration stays: the one-shot Shift results are "
		World.session({}, function(s)
			World.listening(LOG, function(said)
				local engine = s.manager.configuration_snapshot().engine
				local function refused(path, why)
					sharing(RESULTS, path, function() helpers.assert_eq(s.manager.reload(), false) end)
					helpers.assert_eq(last(said), head .. why .. ": " .. path .. ".")
					helpers.assert_true(s.manager.configuration_snapshot().engine == engine)
				end
				refused("/nonexistent/one_shot.json", "unreadable")
				for _, text in ipairs({ "{", "3", '{"magic_key_result":"M"}', '{"results":3,"magic_key_result":"M"}',
					'{"results":[]}', '{"results":[],"magic_key_result":3}' }) do
					with_file(text, function(path) refused(path, "malformed") end)
				end
			end)
		end)
	end)

	helpers.it("uses no one-shot table whose reading did not end well", function()
		local whole = '{"results":[],"magic_key_result":"M"}'
		local Reader = require("core.fs.engine.regular_file_reader")
		local open = Reader.open_source
		World.session({}, function(s)
			for name, stream in pairs({
				["a read that throws"] = { read = function() error("io", 0) end, close = function() return true end },
				["no text"] = { read = function() return nil end, close = function() return true end },
				["a close that throws"] = { read = function() return whole end, close = function() error("io", 0) end },
				["a refused close"] = { read = function() return whole end, close = function() return nil end },
			}) do
				World.listening(LOG, function(said)
					Reader.open_source = function(path) if path == "/table.json" then return stream end return open(path) end
					sharing(RESULTS, "/table.json", function()
						local ok, reloaded = pcall(s.manager.reload)
						Reader.open_source = open
						helpers.assert_eq({ ok, reloaded }, { true, false }, name)
					end)
					helpers.assert_eq(last(said), "error Tap-hold reload failed, the previous configuration stays: "
						.. "the one-shot Shift results are unreadable: /table.json.", name)
				end)
			end
		end)
	end)
end

local function refusal_cases()
	helpers.it("builds nothing through a replaced constructor", function()
		World.session({}, function(s)
			for name, module in pairs({ source = "shortcuts.engine.key_combinations", engine = "tap_hold.engine.engine",
				pairs_engine = "keyboard.engine.keys.combination_engine" }) do
				local target = package.loaded[module]
				local original = target.new
				local restore = World.replace(target, "new", function(...) return original(...) end)
				World.listening(LOG, function(said)
					helpers.assert_eq(s.manager.reload(), false, name)
					helpers.assert_true(ends(last(said), "original pair/base constructors required."), name .. ": " .. last(said))
				end)
				restore()
				helpers.assert_eq(s.manager.reload(), true, name)
			end
		end)
	end)

	helpers.it("needs a folder for the layer file, and a catalogue its engine can remap", function()
		World.session({}, function(s)
			local ok, why = pcall(World.restart, s, { user_path = "tap_hold.toml" })
			helpers.assert_eq({ ok, ends(tostring(why), "tap-hold path needs a configuration folder") }, { false, true })
			local Check = require("tap_hold.engine.catalog_check")
			local restore = World.replace(Check, "require_known_keys", function(catalog)
				error("unknown key among " .. #catalog, 0)
			end)
			ok, why = pcall(World.restart, s, {})
			restore()
			helpers.assert_eq({ ok, tostring(why):match("^unknown key among %d%d") ~= nil }, { false, true })
		end)
	end)

	helpers.it("reports the taps no action here runs, of the general keys and of a keyboard set apart", function()
		local Outdated = require("settings.engine.migration.outdated")
		local kept, told = Outdated.report_in_file, {}
		Outdated.report_in_file = function(file, path, detail)
			told[#told + 1] = table.concat(path, ".") .. ": " .. detail
			return kept(file, path, detail)
		end
		local ok, why = pcall(World.session, { tap_hold_text = ONLY .. '[tap_hold.keys.tab]\ntap_action = "not_here"\n'
			.. '[keyboards.046d_c31c]\nname = "Pad"\n[keyboards.046d_c31c.keys.CapsLock]\ntap_action = "nor_here"\n' }, function()
			local text = table.concat(told, "\n")
			for _, action in ipairs({ "not_here", "nor_here" }) do
				helpers.assert_true(text:find(action, 1, true) ~= nil, action .. " in: " .. text)
			end
		end)
		Outdated.report_in_file = kept
		if not ok then error(why, 0) end
	end)

	helpers.it("answers that the tap-holds are on before any file is read", function()
		World.session({}, function()
			local fresh = helpers.fresh_module("tap_hold.engine.manager")
			helpers.assert_eq({ fresh.is_enabled(), fresh.is_initialized(), fresh.is_active() }, { true, false, false })
		end)
	end)

	helpers.it("offers only the action names that are names", function()
		World.session({ action_names = { "copy", "", 3, "none", false } }, function(s)
			local listed = {}
			for _, id in ipairs(s.manager.tap_actions()) do listed[id] = true end
			helpers.assert_eq({ listed.copy, listed[""], listed[3], listed.none, listed.one_shot_shift, listed.enter },
				{ true, nil, nil, nil, true, true })
		end)
	end)

	helpers.it("offers every tap the engine types and every action sent as keys", function()
		World.session({ action_names = { "copy" } }, function(s, world)
			local typed = package.loaded["tap_hold.engine.engine"].KEY_TAPS
			local restore = World.replace(typed, "a_new_key_tap", 1)
			local answers = {}
			for index, id in ipairs({ "a_new_key_tap", "select_all" }) do
				answers[index] = { s.manager.is_tap_action(id), world.source_options.actions.is_assignable(id) }
			end
			restore()
			helpers.assert_eq(answers, { { true, true }, { true, true } })
			helpers.assert_eq(s.manager.is_tap_action("a_new_key_tap"), false)
		end)
	end)
end

helpers.describe("tap-hold manager: the delays it hands over (manager-construction)", delay_cases)
helpers.describe("tap-hold manager: the one-shot results (manager-construction)", result_cases)
helpers.describe("tap-hold manager: what it does not build (manager-construction)", refusal_cases)
