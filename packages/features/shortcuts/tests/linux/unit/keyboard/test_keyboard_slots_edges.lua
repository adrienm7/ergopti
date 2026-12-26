--- tests/unit/shortcuts/keyboard/test_keyboard_slots_edges.lua

--- ==============================================================================
--- MODULE: Keyboard Slots, Rarer Answers (Linux)
--- DESCRIPTION:
--- The physical rows of the menu, the punctuation slots, a catalogue without
--- the None action, what a reset forgets and when the publication and a claim
--- frame are withdrawn.
--- ==============================================================================

local helpers = require("tests.helpers")
local logged = require("tests.support.logger_capture")
local Fixture = require("tests.support.shortcuts.keyboard_slots_fixture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")
local Paths = require("core.fs.engine.paths")

local toml, with_module, has = Fixture.toml, Fixture.with_module, Fixture.has
local CATALOGUE = "shortcuts/data/actions/modifier_chords.json"
local PHYSICAL = "physical_ctrl_alt_KeyA"

--- Runs a body while the shared key catalogue is `content`.
local function with_catalogue(content, body)
	local list = os.tmpname()
	Sandbox.write_bytes(list, content)
	local real = Paths.shared
	Paths.shared = function(rel) if rel == CATALOGUE then return list end return real(rel) end
	local ok, err = pcall(body)
	Paths.shared = real
	os.remove(list)
	if not ok then error(err, 0) end
end

helpers.describe("keyboard slots: rows and punctuation", function()
	helpers.it("keyboard-edges: the physical choices are listed for the menu on the first ask", function()
		with_module(toml({ [PHYSICAL] = "select_line", primary_a = "select_line" }), {}, function(Shortcuts)
			helpers.assert_eq(Shortcuts.physical_assignments(),
				{ { id = PHYSICAL, label = "Ctrl + Alt + A", action = "select_line" } })
		end)
	end)

	helpers.it("keyboard-edges: an edit before any read checks the file, not an empty memory", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts)
			helpers.assert_eq(Shortcuts.set_action("primary_b", "select_line"), true)
			helpers.assert_eq(Shortcuts.get_action("primary_a"), "select_line")
		end)
	end)

	helpers.it("keyboard-edges: the period and comma keys fire their slots", function()
		with_module(toml({ primary_period = "select_line", primary_comma = "script_reload" }), {}, function(Shortcuts)
			for key, slot in pairs({ ["."] = "primary_period", [","] = "primary_comma" }) do
				local _, fired = Shortcuts.dispatch({ key = key, mods = { ctrl = true } })
				helpers.assert_eq(fired, slot)
			end
		end)
	end)

	helpers.it("keyboard-edges: a chord needs each of its modifiers and no other", function()
		with_module(toml({ alt_b = "select_line", primary_c = "select_line" }), {}, function(Shortcuts)
			for name, press in pairs({
				["alt and ctrl"] = { key = "b", mods = { alt = true, ctrl = true } },
				["alt and super"] = { key = "b", mods = { alt = true, meta = true } },
				["no ctrl"] = { key = "c", mods = {} },
				["super for ctrl"] = { key = "c", mods = { meta = true } },
			}) do
				local _, slot = Shortcuts.dispatch(press)
				helpers.assert_eq(slot, nil, name)
			end
		end)
	end)

	helpers.it("keyboard-edges: a one-key catalogue still offers the ★ row", function()
		with_module(nil, {}, function(Shortcuts)
			with_catalogue('{"keys":[{"id":"a","label":"A"}]}', function()
				helpers.assert_eq(Shortcuts.available_slots("meta_"), { "meta_a", "meta_star" })
			end)
		end)
	end)

	helpers.it("keyboard-edges: an id that is not a text reads as it is", function()
		with_module(nil, {}, function(Shortcuts)
			helpers.assert_eq(Shortcuts.get_slot_label("physical_ctrl_Enter"), "Ctrl + Entrée")
			helpers.assert_eq(Shortcuts.get_slot_label(3), "3")
		end)
	end)
end)

helpers.describe("keyboard slots: a catalogue without the None action", function()
	helpers.it("keyboard-edges: None stays a choice of its own", function()
		with_module(toml({ primary_a = "none" }), { primary_b = "none" }, function(Shortcuts, seen)
			local known = seen.catalogue.is_assignable
			seen.catalogue.is_assignable = function(id) return id ~= "none" and known(id) end
			local lines = logged(function() Shortcuts.get_assignments() end)
			helpers.assert_eq(has(lines, "warn", "primary_a"), false)
			local state = Shortcuts.configuration_candidate({ shortcuts = { keyboard = { primary_a = "none" } } }, true)
			helpers.assert_eq(state, { assignments = {}, explicit_assignments = { primary_a = "none" } })
			local owner = {}
			Shortcuts.acquire_configuration(owner)
			helpers.assert_eq(Shortcuts.apply_configuration(owner, state), true)
		end)
	end)

	helpers.it("keyboard-edges: a refused entry in either map refuses the whole map", function()
		with_module(nil, {}, function(Shortcuts)
			local owner = {}
			Shortcuts.acquire_configuration(owner)
			for name, rows in pairs({ slot = { bogus = "select_line" }, action = { primary_a = "retired" },
				type = { primary_a = 3 } }) do
				helpers.assert_eq(Shortcuts.apply_configuration(owner,
					{ assignments = rows, explicit_assignments = {} }), false, name)
				helpers.assert_eq(Shortcuts.apply_configuration(owner,
					{ assignments = {}, explicit_assignments = rows }), false, name)
			end
		end)
	end)

	helpers.it("keyboard-edges: a retired action is named with why", function()
		with_module(toml({ primary_a = "retired" }), {}, function(Shortcuts)
			local lines = logged(function() Shortcuts.get_assignments() end)
			helpers.assert_true(has(lines, "warn", "(action 'retired' no longer exists)"), table.concat(lines, "\n"))
		end)
	end)

	helpers.it("keyboard-edges: a catalogue that goes away during the load is said", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts)
			local read = Writer.read_classified
			local preload = package.preload["gestures.engine.manager"]
			Writer.read_classified = function(...)
				package.loaded["gestures.engine.manager"] = nil
				package.preload["gestures.engine.manager"] = function() error("gone") end
				return read(...)
			end
			local ran, err = pcall(Shortcuts.get_assignments)
			Writer.read_classified, package.preload["gestures.engine.manager"] = read, preload
			helpers.assert_eq(ran, false)
			helpers.assert_true(tostring(err):find("action catalogue went away", 1, true) ~= nil, tostring(err))
		end)
	end)

	helpers.it("keyboard-edges: the ★ decision without a catalogue says so", function()
		with_module(nil, {}, function(Shortcuts)
			Shortcuts.get_assignments()
			local restore = helpers.keep_loaded({ "shortcuts.engine.star_key_source", "gestures.engine.manager" })
			package.loaded["shortcuts.engine.star_key_source"] = {
				source = function() return { generation = 1, status = "ready", candidates = {} } end,
				known_codes = function() return {} end,
			}
			package.loaded["gestures.engine.manager"] = nil
			local preload = package.preload["gestures.engine.manager"]
			package.preload["gestures.engine.manager"] = function() error("gone") end
			local ran, err = pcall(Shortcuts.star_slot_decision, {})
			package.preload["gestures.engine.manager"] = preload
			restore()
			helpers.assert_eq(ran, false)
			helpers.assert_true(tostring(err):find("action catalogue is unavailable", 1, true) ~= nil, tostring(err))
		end)
	end)
end)

helpers.describe("keyboard slots: what is read once and reported", function()
	helpers.it("keyboard-edges: a loaded catalogue says how many keys it has", function()
		with_module(nil, {}, function(Shortcuts)
			local lines = logged(function() Shortcuts.available_slots("primary_") end)
			helpers.assert_true(has(lines, "debug", "shortcuts.engine.keyboard_shortcuts Key catalogue loaded (40 key(s))"),
				table.concat(lines, "\n"))
		end)
	end)

	helpers.it("keyboard-edges: without a JSON decoder the catalogue is reported once", function()
		with_module(nil, {}, function(Shortcuts)
			local name = "core.text.engine.json"
			local loaded, preload = package.loaded[name], package.preload[name]
			package.loaded[name] = nil
			package.preload[name] = function() error("no decoder") end
			local ran, lines = pcall(logged, function()
				helpers.assert_eq(Shortcuts.available_slots("primary_"), {})
				helpers.assert_eq(Shortcuts.available_slots("alt_"), {})
			end)
			package.loaded[name], package.preload[name] = loaded, preload
			helpers.assert_true(ran, tostring(lines))
			helpers.assert_eq(#lines, 1, table.concat(lines, "\n"))
			helpers.assert_true(has(lines, "error", "No JSON decoder"), lines[1])
		end)
	end)

	helpers.it("keyboard-edges: the physical registry is read once, and only for physical slots", function()
		with_module(nil, {}, function(Shortcuts)
			local read, reads = Writer.read_classified, 0
			Writer.read_classified = function(path, ...)
				if path:find("physical_keys.json", 1, true) then reads = reads + 1 end
				return read(path, ...)
			end
			helpers.assert_eq(Shortcuts.physical_slot_descriptor("primary_a"), nil)
			helpers.assert_eq(reads, 0)
			Shortcuts.physical_code(30)
			Shortcuts.physical_code(30)
			Writer.read_classified = read
			helpers.assert_eq(reads, 1)
		end)
	end)

	helpers.it("keyboard-edges: a registry with no path is named", function()
		with_module(nil, {}, function(Shortcuts)
			local real = Paths.shared
			Paths.shared = function() return nil end
			local ran, err = pcall(Shortcuts.physical_code, 30)
			Paths.shared = real
			helpers.assert_eq(ran, false)
			helpers.assert_true(tostring(err):find("registry path unavailable", 1, true) ~= nil, tostring(err))
		end)
	end)
end)

helpers.describe("keyboard slots: what a reset and a withdrawal forget", function()
	helpers.it("keyboard-edges: a reset reads the file and the catalogue again", function()
		with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
			helpers.assert_eq(Shortcuts.get_action("primary_a"), "select_line")
			Shortcuts.available_slots("primary_")
			Sandbox.write_bytes(seen.path, toml({ primary_a = "script_reload" }))
			Shortcuts._reset()
			helpers.assert_eq(Shortcuts.configuration_paths({}), {}, "nothing live is left")
			with_catalogue('{"keys":[{"id":"a","label":"A"}]}', function()
				helpers.assert_eq(Shortcuts.available_slots("primary_"), { "primary_a" })
				helpers.assert_eq(Shortcuts.get_assignments(), { primary_a = "script_reload" })
			end)
		end)
	end)

	helpers.it("keyboard-edges: a publication needs both reads, again after a reset", function()
		with_module(nil, {}, function(Shortcuts)
			local function both()
				Shortcuts.available_slots("primary_")
				Shortcuts.physical_code(30)
			end
			both()
			helpers.assert_not_nil(Shortcuts.published_binding_catalogue())
			Shortcuts._reset()
			Shortcuts.physical_code(30)
			helpers.assert_eq(Shortcuts.published_binding_catalogue(), nil, "the key catalogue is unread")
			Shortcuts._reset()
			Shortcuts.available_slots("primary_")
			helpers.assert_eq(Shortcuts.published_binding_catalogue(), nil, "the registry is unread")
			both()
			helpers.assert_not_nil(Shortcuts.published_binding_catalogue())
			local accessor = Shortcuts.published_binding_catalogue
			Shortcuts.published_binding_catalogue = function() return accessor() end
			helpers.assert_eq(accessor(), nil, "a replaced accessor publishes nothing")
			Shortcuts.published_binding_catalogue = accessor
		end)
	end)
end)

helpers.describe("keyboard slots: when a claim frame is withdrawn", function()
	helpers.it("keyboard-edges: a row the file added or lost yields no claim frame", function()
		for name, rows in pairs({ added = { primary_a = "select_line", primary_b = "select_line" }, lost = {} }) do
			with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
				Shortcuts.get_assignments()
				Sandbox.write_bytes(seen.path, toml(rows))
				helpers.assert_eq(Shortcuts.capture_collision_inventory(), nil, name)
			end)
		end
	end)

	helpers.it("keyboard-edges: a route or status moving under the frame's read expires it", function()
		local moves = {
			route = function(seen, read, path) seen.route = path .. ".moved" return read(path) end,
			status = function(_, read, path) return (read(path)), "absent" end,
		}
		for name, move in pairs(moves) do
			with_module(toml({ primary_a = "select_line" }), {}, function(Shortcuts, seen)
				local read, moving = Writer.read_classified, false
				Writer.read_classified = function(path, ...)
					if moving and path == seen.path then return move(seen, read, path) end
					return read(path, ...)
				end
				local frame = Shortcuts.capture_collision_inventory()
				helpers.assert_eq(frame.current(), true, name)
				moving = true
				helpers.assert_eq(frame.current(), false, name)
			end)
		end
	end)

	helpers.it("keyboard-edges: the claims form a list without holes", function()
		local rows = { primary_a = "select_line", primary_b = "select_line", [PHYSICAL] = "select_line",
			physical_ctrl_KeyA = "select_line" }
		with_module(toml(rows), {}, function(Shortcuts)
			local claims = Shortcuts.capture_collision_inventory().claims
			local count = 0
			for index in pairs(claims) do
				count = count + 1
				helpers.assert_true(index >= 1 and index <= 4, tostring(index))
			end
			helpers.assert_eq(count, 4)
		end)
	end)
end)
