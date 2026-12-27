--- tests/unit/keyboard/tap_hold/manager/test_manager_inventory_refusals.lua

--- ==============================================================================
--- MODULE: Which Keys The Tap-Holds Reserve, And When They Say Nothing (Linux)
--- DESCRIPTION:
--- The collision inventory names each key a tap-hold, a layer or a keyboard set
--- apart takes for itself. It answers nothing as soon as one thing it rests on
--- differs: the engine's rows, a key in use, the files or the installed engine.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.unit.keyboard.tap_hold.manager.manager_session")

local CAPS, LEFT_ALT = 58, 56

-- Two keys and no typing key: the engine stands alone, no key pair around it.
local TWO_KEYS = "[tap_hold]\nenabled = true\ninherit_defaults = false\n"
	.. "[tap_hold.keys.caps_lock]\nenabled = true\ntap_action = \"enter\"\nhold_modifier = \"ctrl\"\n"
	.. "[tap_hold.keys.left_alt]\ntap_action = \"backspace\"\nhold_layer = \"nav\"\n"
	.. "[tap_hold.keys.tab]\nenabled = false\ntap_action = \"copy\"\n"
local PAD = '[keyboards.046d_c31c]\nname = "Pad"\n[keyboards.046d_c31c.keys.Escape]\ntap_action = "copy"\n'

local function inventory(s) return function() return s.manager.capture_collision_inventory() end end
local function engine_of(s) return s.manager.configuration_snapshot().engine end

--- The names of what a capture reserves, sorted, and how many are a layer's.
local function reserved(s)
	local names, layer = {}, 0
	for _, claim in ipairs(assert(s.manager.capture_collision_inventory()).claims) do
		if claim.binding:find("^nav_layer__") then layer = layer + 1 else names[#names + 1] = claim.binding end
	end
	table.sort(names)
	return names, layer
end

local function claim_cases()
	helpers.it("reserves each running key, the layer's only while a key holds it", function()
		Session.run({ text = TWO_KEYS, layers = true }, function(s)
			local names, layer = reserved(s)
			helpers.assert_eq(names, { "tap_hold__caps_lock", "tap_hold__left_alt" })
			helpers.assert_true(layer > 10, "the recommended layer binds more keys than that")
			local row = engine_of(s).by_code[LEFT_ALT]
			for _, none in ipairs({ "", 3 }) do
				row.layer = none
				names, layer = reserved(s)
				helpers.assert_eq({ #names, layer }, { 2, 0 }, "a key that holds " .. tostring(none))
			end
		end)
	end)

	helpers.it("reserves the keys a keyboard sets apart", function()
		Session.run({ text = TWO_KEYS .. PAD }, function(s)
			local names, layer = reserved(s)
			helpers.assert_eq({ names, layer }, { { "tap_hold__046d_c31c__Escape", "tap_hold__caps_lock", "tap_hold__left_alt" }, 0 })
			helpers.assert_eq(s.manager.set_enabled(false), true, "the keyboard's own nodes are given back")
		end)
	end)

	helpers.it("reserves nothing while the tap-holds are off, whatever their rows become", function()
		for name, off in pairs({
			switch = function(s) return s.manager.set_enabled(false) end,
			file = function(s) Session.save(s, (TWO_KEYS:gsub("enabled = true", "enabled = false", 1))); return s.manager.reload() end,
			["no file"] = function(s) return os.remove(s.config_path) and s.manager.reload() end,
		}) do
			Session.run({ text = TWO_KEYS }, function(s)
				helpers.assert_eq(off(s), true, name)
				local frame = assert(s.manager.capture_collision_inventory(), name)
				helpers.assert_eq({ frame.claims, frame.current() }, { {}, true }, name)
				engine_of(s).by_code[CAPS] = nil
				helpers.assert_eq(frame.current(), true, name)
			end)
		end
	end)
end

local function unread_cases()
	helpers.it("reads no file when it cannot answer", function()
		for name, change in pairs({
			paused = function(s) s.manager.set_paused(true) end,
			["another loader"] = function() require("tap_hold.engine.loader").load = function() end end,
			["another catalogue"] = function(s) s.manager.key_catalog()[1].id = "other" end,
			["a layer in use"] = function(s) engine_of(s).layer_depth = 1 end,
		}) do
			Session.run({ text = TWO_KEYS, layers = true }, function(s)
				change(s)
				Session.assert_unanswered(s, 0, inventory(s), name)
			end)
		end
		Session.run({ idle = true }, function(s)
			Session.assert_unanswered(s, 0, inventory(s), "before the start")
			s.install = function() return false end
			helpers.assert_eq(s.start(), false)
			Session.assert_unanswered(s, 0, inventory(s), "after a refused start")
		end)
	end)

	helpers.it("answers nothing when the files say something else than what runs", function()
		for name, text in pairs({ keys = TWO_KEYS:gsub('"enter"', '"copy"'), keyboards = TWO_KEYS .. PAD,
			switch = TWO_KEYS:gsub("enabled = true", "enabled = false", 1) }) do
			Session.run({ text = TWO_KEYS }, function(s)
				Session.save(s, text)
				Session.assert_unanswered(s, 3, inventory(s), name)
			end)
		end
	end)

	helpers.it("answers nothing over a file read without a content", function()
		for _, name in ipairs({ "path", "defaults" }) do
			Session.run({ text = TWO_KEYS }, function(s)
				s.on_read = function(path) if path == s[name] then return { nil, "ok" } end end
				Session.assert_unanswered(s, 3, inventory(s), name)
			end)
		end
	end)

	helpers.it("answers nothing when the layer or the loader changes during its readings", function()
		for name, change in pairs({
			layer = function(s) engine_of(s).layer_depth = 1 end,
			loader = function() require("tap_hold.engine.loader").load = function() end end,
		}) do
			Session.run({ text = TWO_KEYS, layers = true }, function(s)
				Session.at_reading(s, 1, function() change(s) end)
				Session.assert_unanswered(s, 3, inventory(s), name)
			end)
		end
	end)

	helpers.it("answers nothing when a file changed during its first or its last check", function()
		for _, reading in ipairs({ 4, 7 }) do
			Session.run({ text = TWO_KEYS }, function(s)
				Session.at_reading(s, reading, function() return { "another", "ok" } end)
				Session.assert_unanswered(s, reading + 2, inventory(s), "reading " .. reading)
			end)
		end
	end)
end

local function engine_cases()
	helpers.it("answers nothing for a row that is another key's", function()
		for name, change in pairs({
			id = function(rows) rows[CAPS].id = "tab" end,
			["no row"] = function(rows) rows[CAPS] = "caps_lock" end,
		}) do
			Session.run({ text = TWO_KEYS }, function(s)
				change(engine_of(s).by_code)
				Session.assert_unanswered(s, 3, inventory(s), name)
			end)
		end
	end)

	helpers.it("answers nothing for an engine the hook lost, or keeps while a menu edits", function()
		Session.run({ text = TWO_KEYS }, function(s)
			s.install = function() error("unplugged", 0) end
			helpers.assert_eq(s.manager.reload(), false)
			Session.assert_unanswered(s, 6, inventory(s), "lost")
		end)
		Session.run({ text = TWO_KEYS }, function(s)
			s.install = function() return false end
			local owner = s.manager.configuration_snapshot().combinations
			helpers.assert_eq({ owner.acquire_configuration({}), owner.configuration_pending() }, { false, true })
			Session.assert_unanswered(s, 6, inventory(s), "pending")
		end)
	end)

	helpers.it("retires what it answered when a row or a key in use changes", function()
		for _, text in ipairs({ TWO_KEYS, Session.PRESET }) do
			Session.run({ text = text }, function(s)
				local engine, frame = engine_of(s), assert(s.manager.capture_collision_inventory())
				local rows = engine.by_code
				local copy = {}
				for field, value in pairs(rows[CAPS]) do copy[field] = value end
				for _, change in ipairs({ { engine, "layer_depth", 1 }, { engine, "held", { [30] = {} } },
					{ engine, "key_refs", { [30] = 1 } }, { engine, "physical_down", { [30] = true } },
					{ rows, CAPS, copy }, { rows[CAPS], "tap", "copy" } }) do
					local target, field = change[1], change[2]
					local kept = rawget(target, field)
					rawset(target, field, change[3])
					helpers.assert_eq({ frame.current(), frame.sealed() }, { false, false }, tostring(field))
					rawset(target, field, kept)
					helpers.assert_eq({ frame.current(), frame.sealed() }, { true, true }, tostring(field))
				end
			end)
		end
	end)

	helpers.it("retires a layer's keys while a press waits, a one-shot is armed or a key passes", function()
		Session.run({ text = TWO_KEYS, layers = true }, function(s)
			local engine, frame = engine_of(s), assert(s.manager.capture_collision_inventory())
			for field, value in pairs({ undecided = {}, one_shot_until = 1, native_keys = { [30] = true } }) do
				local kept = rawget(engine, field)
				rawset(engine, field, value)
				helpers.assert_eq({ frame.current(), frame.sealed() }, { false, false }, field)
				rawset(engine, field, kept)
				helpers.assert_eq({ frame.current(), frame.sealed() }, { true, true }, field)
			end
		end)
	end)

	helpers.it("takes what an engine does not count for nothing in use", function()
		Session.run({ text = TWO_KEYS }, function(s)
			local engine, frame = engine_of(s), assert(s.manager.capture_collision_inventory())
			for _, field in ipairs({ "layer_depth", "held", "key_refs", "physical_down" }) do
				local kept = rawget(engine, field)
				rawset(engine, field, nil)
				helpers.assert_eq(frame.current(), true, field)
				rawset(engine, field, kept)
			end
		end)
	end)
end

local function source_cases()
	helpers.it("retires what it answered for each file, and reads nothing more after", function()
		Session.run({ text = TWO_KEYS }, function(s)
			Session.assert_reads_all(s, assert(s.manager.capture_collision_inventory()).current)
		end)
	end)

	helpers.it("retires what it answered when the layers are saved, or the shared files are elsewhere", function()
		Session.run({ text = TWO_KEYS, layers = true }, function(s)
			local frame = assert(s.manager.capture_collision_inventory())
			local Paths, index = require("core.fs.engine.paths"), 1
			local name, root = debug.getupvalue(Paths.shared_root, index)
			while name ~= "_shared_root" do
				index = index + 1
				name, root = debug.getupvalue(Paths.shared_root, index)
				assert(name, "the shared folder is remembered")
			end
			debug.setupvalue(Paths.shared_root, index, root .. "/.")
			local elsewhere = frame.current()
			debug.setupvalue(Paths.shared_root, index, root)
			helpers.assert_eq({ elsewhere, frame.current() }, { false, true })
			local file = assert(io.open(s.folder .. "/layers.toml", "a"))
			assert(file:write("# saved\n"))
			assert(file:close())
			helpers.assert_eq({ frame.current(), frame.sealed() }, { false, true })
		end)
	end)
end

helpers.describe("tap-hold manager: the keys it reserves (inventory-refusals)", claim_cases)
helpers.describe("tap-hold manager: an inventory it does not give (inventory-refusals)", unread_cases)
helpers.describe("tap-hold manager: an inventory and its engine (inventory-refusals)", engine_cases)
helpers.describe("tap-hold manager: an inventory and its files (inventory-refusals)", source_cases)
