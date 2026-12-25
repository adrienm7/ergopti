--- tests/unit/layouts/engine/registry/test_emulation_keys.lua

--- ==============================================================================
--- MODULE: Layout Emulation, a press and what it leaves behind
--- DESCRIPTION:
--- Every output of a grabbed press in order, with the key each character is
--- credited to, over the shipped Ergopti layout: the routes a text takes, what
--- a failed output undoes, whose repeats a callback answers for, and what the
--- menu reads. A press consumed without its text is a lost letter and a
--- pending accent kept too long lands on the next one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.layouts.emulation_world")

local KEY, event = World.KEY, World.event
local ERGOPTI = { ergopti_base = true, ergopti_variant = "ergopti", ergopti_alt_gr = true }

--- The Ergopti layout with some [layout] leaves changed.
local function ergopti(leaves, changes)
	local layout = {}
	for name, value in pairs(ERGOPTI) do layout[name] = value end
	for name, value in pairs(leaves or {}) do layout[name] = value end
	return World.build(layout, changes)
end

--- Calls a function that must raise at its caller, here; answers the error.
local function raised(fn, argument)
	local ok, err = pcall(function() local result = fn(argument); return result end)
	helpers.assert_eq(ok, false)
	helpers.assert_true(tostring(err):find("test_emulation_keys.lua", 1, true) ~= nil, tostring(err))
	return tostring(err)
end

local function start_cases()
	helpers.it("names each collaborator it is missing", function()
		local M, world = ergopti()
		for _, name in ipairs({ "read_config", "default_for", "source", "keycodes", "registry", "type_text", "dispatch_char",
			"emit_shortcut", "emit_key", "now_ms", "caps_locked", "is_active", "ergopti_family", "typed_text", "resolve_key" }) do
			M._reset_for_test()
			local deps = World.deps(world)
			deps[name] = nil
			local err = raised(M.init, deps)
			helpers.assert_true(err:find("needs " .. name, 1, true) ~= nil, err)
			helpers.assert_eq(M.reload_if_started(), nil, "a refused start leaves nothing behind")
		end
	end)

	helpers.it("refuses a missing table, a registry without keys and a second start", function()
		local M, world = ergopti()
		local twice = raised(M.init, World.deps(world))
		helpers.assert_true(twice:find("already initialized", 1, true) ~= nil, twice)
		M._reset_for_test()
		local missing = raised(M.init, nil)
		helpers.assert_true(missing:find("needs its collaborators", 1, true) ~= nil, missing)
		for _, registry in ipairs({ false, {}, { keys = "none" } }) do
			local deps = World.deps(world)
			deps.registry = function() return registry end
			local err = raised(M.init, deps)
			helpers.assert_true(err:find("physical-key registry", 1, true) ~= nil, err)
		end
	end)

	helpers.it("maps only the registry's keys, never its other entries", function()
		local M, world = ergopti()
		M._reset_for_test()
		local deps = World.deps(world)
		local whole = deps.registry
		-- The start reads the codes, the load after it reads the rows.
		deps.registry = function()
			deps.registry = whole
			return { keys = { KeyQ = { kind = "key", evdev = KEY.KeyQ }, KeyD = { kind = "button", evdev = KEY.KeyD },
				KeyA = { kind = "key", evdev = "30" }, KeyC = false } }
		end
		M.init(deps)
		helpers.assert_eq(M.reload_if_started(), true)
		helpers.assert_eq(M.legend_for_evdev(KEY.KeyQ), "è")
		for _, code in ipairs({ KEY.KeyD, KEY.KeyA, KEY.KeyC }) do helpers.assert_eq(M.legend_for_evdev(code), nil) end
	end)

	helpers.it("answers nothing and takes no key until it is started", function()
		local M = ergopti()
		M._reset_for_test()
		local early = raised(M.reload)
		helpers.assert_true(early:find("needs M.init first", 1, true) ~= nil, early)
		helpers.assert_eq(M.legend("KeyQ"), nil)
		helpers.assert_eq(M.legend_for_evdev(KEY.KeyQ), nil)
		helpers.assert_eq(M.levels(), nil)
		helpers.assert_eq(M.accented_layout_letter("e_grave"), nil)
		helpers.assert_eq(M.drop_pending_dead_key(), false)
		helpers.assert_eq(M.on_key(event("KeyQ")), false)
		helpers.assert_eq(M.on_held_modifier_key(event("CapsLock")), nil)
		helpers.assert_eq(M.holds_modifier_key("CapsLock"), false)
		helpers.assert_eq(M.owns_chord(event("KeyQ", { ctrl = true })), false)
		helpers.assert_eq(M.chord_key(event("KeyQ", { ctrl = true })), nil)
		helpers.assert_eq(M.status(), { active = false, ergopti = false, number_row = false })
		M.reset()
	end)
end

local function menu_cases()
	helpers.it("answers what the running layout types, and nothing once it is off", function()
		local M, world = ergopti({ emulate_bottom_row = false })
		helpers.assert_eq(world.reloaded, true)
		helpers.assert_eq(M.status(), { active = true, id = "ergopti", ergopti = true, number_row = true })
		helpers.assert_eq(M.legend("KeyQ"), "è")
		helpers.assert_eq(M.legend("KeyC"), nil, "the row left to the system layout")
		helpers.assert_eq(M.legend_for_evdev(KEY.KeyD), "e")
		helpers.assert_eq(M.legend_for_evdev(9999), nil, "a key the registry does not name")
		helpers.assert_eq(type(M.levels()), "table")
		world.config.layout.ergopti_variant = "none"
		helpers.assert_eq(M.reload_if_started(), true)
		helpers.assert_eq(M.legend("KeyQ"), nil)
		helpers.assert_eq(M.levels(), nil)
		helpers.assert_eq(M.status(), { active = false, ergopti = false, number_row = false })
		world.config.layout.emulated_layout = "missing"
		helpers.assert_eq(M.reload_if_started(), false)
		helpers.assert_eq(M.status().error, "no layout missing")
	end)

	helpers.it("says whether a configuration types the base layer, without starting", function()
		local M = ergopti()
		M._reset_for_test()
		local default_for = require("menu.engine.manifest_reader").default_for
		local function base(layout) return M.configured_base({ layout = layout }, default_for) end
		helpers.assert_eq(base({ ergopti_variant = "ergopti", ergopti_base = true, ergopti_alt_gr = false }), true)
		helpers.assert_eq(base({ ergopti_variant = "ergopti", ergopti_base = false, ergopti_alt_gr = true }), false)
		helpers.assert_eq(base({ ergopti_variant = "none", ergopti_base = true }), false)
		helpers.assert_eq(base({ ergopti_variant = 3, emulated_layout = "ergol", ergopti_base = true }), true,
			"an outdated leaf is passed over")
	end)
end

local function letter_cases()
	helpers.it("names the layout's own letter for an accented key of the Ergopti family alone", function()
		local M, world = ergopti()
		helpers.assert_eq(M.accented_layout_letter("e_grave"), "z")
		helpers.assert_eq(M.accented_layout_letter("star"), nil, "this variant types no ★")
		local unknown = raised(M.accented_layout_letter, "e_umlaut")
		helpers.assert_true(unknown:find("unknown accented shortcut e_umlaut", 1, true) ~= nil, unknown)
		world.config.layout.emulated_layout = "ergol"
		M.reload()
		helpers.assert_eq(M.status().ergopti, false)
		helpers.assert_eq(M.accented_layout_letter("e_grave"), nil)
	end)

	helpers.it("defines no letter for another family that types the same accents", function()
		local M, world = ergopti({}, { source = function(id)
			local source = World.shipped(id)
			source.family = "other"
			return source
		end })
		helpers.assert_eq(M.legend("KeyQ"), "è")
		helpers.assert_eq(M.accented_layout_letter("e_grave"), nil)
		helpers.assert_eq(world.lines, { "info", "info" }, "started, then loaded without a warning")
	end)

	-- Ergopti's é key sends c in a chord; Bépo's own é key sends é.
	helpers.it("gives no other family the letters of Ergopti's accented keys", function()
		local M = World.build({ emulated_layout = "bepo", ergopti_base = true })
		helpers.assert_eq(M.legend("KeyW"), "é")
		helpers.assert_eq(M.chord_key(event("KeyW", { ctrl = true })), "é")
	end)

	helpers.it("warns of a family that cannot be read", function()
		local _, world = ergopti({}, { family = function() error("no registry", 0) end, source = function(id)
			local source = World.shipped(id)
			source.family = nil
			return source
		end })
		helpers.assert_eq(world.lines, { "info", "warn", "info" })
	end)

	helpers.it("takes a layout without a family for no Ergopti one, whatever the family answers", function()
		for _, family in ipairs({ function() return nil end, function() error("no registry", 0) end }) do
			local M, world = ergopti({}, { family = family, source = function(id)
				local source = World.shipped(id)
				source.family = nil
				return source
			end })
			helpers.assert_eq(world.reloaded, true, "the layout still types")
			helpers.assert_eq(M.status().ergopti, false)
			helpers.assert_eq(M.accented_layout_letter("e_grave"), nil)
		end
	end)

	helpers.it("sends the picked letter while the Shortcuts master is on, its default when unset", function()
		local M, world = ergopti()
		local function chord(master, default)
			world.config.shortcuts = { enabled = master, e_grave = { letter = "k" } }
			world.defaults["shortcuts.enabled"] = default
			M.reload()
			return M.chord_key(event("KeyQ", { ctrl = true }))
		end
		helpers.assert_eq(chord(true, false), "k")
		helpers.assert_eq(chord(false, true), "z", "switched off: the layout's own letter")
		helpers.assert_eq(chord(nil, true), "k")
		helpers.assert_eq(chord(nil, false), "z")
		helpers.assert_eq(chord("yes", false), "z", "an outdated value is the default")
		world.config.shortcuts = nil
		M.reload()
		helpers.assert_eq(M.chord_key(event("KeyQ", { ctrl = true })), "z", "nothing picked")
	end)
end

local function route_cases()
	helpers.it("credits each character to the key that typed it", function()
		local M, world = ergopti()
		helpers.assert_eq(M.on_key(event("KeyQ")), true)
		helpers.assert_eq(world.take(), "type:è char:è@16")
		M.on_key(event("Backslash"))
		helpers.assert_eq(world.take(), "", "a pending accent types nothing")
		M.on_key(event("KeyA", { altgr = true }))
		helpers.assert_eq(world.take(), "type:^< char:^@30 char:<@30", "both characters, one text")
	end)

	helpers.it("ends a pending accent on a key left to the system layout", function()
		local M, world = ergopti({ emulate_bottom_row = false })
		M.on_key(event("Backslash"))
		helpers.assert_eq(M.on_key(event("KeyC", {}, "c")), true, "the accent composes with the system's c")
		helpers.assert_eq(world.take():match("^type:(%S+)"), "ç")
		M.on_key(event("Backslash"))
		helpers.assert_eq(M.on_key(event("KeyC")), false, "a key typing nothing known still passes")
		helpers.assert_eq(world.take(), "type:^ char:^@46")
	end)

	helpers.it("forgets the accent a text that could not be typed left pending", function()
		local M, world = ergopti()
		M.on_key(event("Backslash"))
		world.typable = false
		helpers.assert_eq(M.on_key(event("KeyD", { altgr = true, shift = true })), false)
		helpers.assert_eq(world.take(), "type:^", "the character path hears of nothing")
		helpers.assert_eq(world.errors, 1)
		world.typable = true
		M.on_key(event("KeyD"))
		helpers.assert_eq(world.take(), "type:e char:e@32", "the superscript does not land on the next key")
	end)

	helpers.it("forgets a pending accent on a reset", function()
		local M, world = ergopti()
		M.on_key(event("Backslash"))
		M.reset()
		M.on_key(event("KeyD"))
		helpers.assert_eq(world.take(), "type:e char:e@32")
	end)

	helpers.it("types with Caps Lock on, and gives no held key then", function()
		local M, world = ergopti({}, { caps = true, steps = { ["È"] = { keycode = 26, mods = {} } } })
		local _, _, _, hold = M.on_key(event("KeyQ"))
		helpers.assert_eq(hold, nil)
		helpers.assert_eq(world.take(), "type:È char:È@16")
	end)

	helpers.it("lets the system's key through after the accent it ends, even with a key to hold", function()
		local M, world = ergopti({ emulate_bottom_row = false }, { steps = { ["^"] = { keycode = 26, mods = {} } } })
		M.on_key(event("Backslash"))
		local consumed, _, _, hold = M.on_key(event("KeyC"))
		helpers.assert_eq({ consumed, hold }, { false, nil })
		helpers.assert_eq(world.take(), "type:^ char:^@46")
	end)

	helpers.it("holds the session layout's key under exactly the modifiers of the hand", function()
		local M, world = ergopti({}, { steps = { ["<"] = { keycode = 86, mods = { "altgr" } }, e = { keycode = 18, mods = { "shift" } },
			["E"] = { keycode = 18, mods = { "shift" } } } })
		local function held(code, mods) return (select(4, M.on_key(event(code, mods))) or {}).code end
		helpers.assert_eq(held("KeyA", { altgr = true }), 86)
		helpers.assert_eq(world.take(), "", "nothing before its down is on the wire")
		helpers.assert_eq(held("KeyD", { shift = true }), 18)
		helpers.assert_eq(held("KeyD"), nil, "the step needs a Shift the hand does not hold")
	end)
end

local function refused_cases()
	helpers.it("passes every key it cannot name and every press it cannot read", function()
		local M, world = ergopti()
		helpers.assert_eq(M.on_key(nil), false)
		helpers.assert_eq(M.on_key({ code = 9999, mods = {} }), false)
		helpers.assert_eq(M.on_key({ code = KEY.KeyQ }), true, "a press without modifiers is a bare one")
		helpers.assert_eq(world.take(), "type:è char:è@16")
		for _, name in ipairs({ "owns_chord", "chord_key" }) do
			helpers.assert_true(not M[name](nil), name)
			helpers.assert_true(not M[name]({ code = 9999, mods = { ctrl = true } }), name)
			helpers.assert_true(not M[name]({ code = KEY.KeyQ }), name)
			for _, mod in ipairs({ "ctrl", "alt", "meta" }) do
				helpers.assert_true(M[name](event("KeyQ", { [mod] = true })), name .. " " .. mod)
			end
			world.active = false
			helpers.assert_true(not M[name](event("KeyQ", { ctrl = true })), name .. " while paused")
			world.active = true
		end
	end)

	helpers.it("leaves the chord's own key when the emulated one cannot be pressed", function()
		local M, world = ergopti({}, { pressable = false })
		local consumed, on_repeat = M.on_key(event("KeyQ", { ctrl = true, shift = true }))
		helpers.assert_eq(consumed, false)
		helpers.assert_eq(on_repeat, nil)
		helpers.assert_eq(world.take(), "chord:ctrl+shift+z@16")
		helpers.assert_eq(world.errors, 1)
		world.pressable = true
		for _, mod in ipairs({ "alt", "meta" }) do
			helpers.assert_eq(M.on_key(event("KeyQ", { [mod] = true })), true)
			helpers.assert_eq(world.take(), "chord:" .. mod .. "+z@16")
		end
		helpers.assert_eq(world.errors, 1)
	end)
end

--- A repeat answers for its own key, in its own session, while the driver runs.
local function check_repeats(M, world, first, output)
	local consumed, on_repeat = M.on_key(first)
	helpers.assert_eq(consumed, true)
	world.take()
	helpers.assert_eq(on_repeat(first), true)
	helpers.assert_eq(world.take(), output)
	helpers.assert_eq(on_repeat(nil), false)
	helpers.assert_eq(on_repeat({ code = 9999, mods = {} }), false)
	helpers.assert_eq(world.take(), "")
	return on_repeat
end

local function repeat_cases()
	local routes = {
		{ "a typed text", event("KeyQ"), {}, "type:è char:è@16" },
		{ "a chord", event("KeyQ", { ctrl = true }), {}, "chord:ctrl+z@16" },
		{ "a held key", event("KeyQ"), { ["è"] = { keycode = 26, mods = {} } }, "char:è@16" },
	}
	for _, route in ipairs(routes) do
		helpers.it("repeats " .. route[1] .. " for its own key until a reload", function()
			local M, world = ergopti({}, { steps = route[3] })
			local on_repeat = check_repeats(M, world, route[2], route[4])
			M.reload()
			helpers.assert_eq(on_repeat(route[2]), false, "the press was of the layout before")
			helpers.assert_eq(world.take(), "")
		end)
	end

	helpers.it("stops the repeats of a typed text and of a chord while paused", function()
		for _, mods in ipairs({ {}, { ctrl = true } }) do
			local M, world = ergopti()
			local _, on_repeat = M.on_key(event("KeyQ", mods))
			world.take()
			world.active = false
			helpers.assert_eq(on_repeat(event("KeyQ", mods)), false)
			helpers.assert_eq(world.take(), "")
		end
	end)

	helpers.it("sends the character of a held key once its down is written", function()
		local M, world = ergopti({}, { steps = { ["è"] = { keycode = 26, mods = {} } } })
		local _, _, on_release, hold = M.on_key(event("KeyQ"))
		helpers.assert_eq(on_release, nil)
		helpers.assert_eq(world.take(), "")
		hold.after()
		helpers.assert_eq(world.take(), "char:è@16")
	end)
end

helpers.describe("layout emulation: starting", start_cases)
helpers.describe("layout emulation: what the menu reads", menu_cases)
helpers.describe("layout emulation: the letters of the accented keys", letter_cases)
helpers.describe("layout emulation: the route of a press", route_cases)
helpers.describe("layout emulation: the presses it leaves alone", refused_cases)
helpers.describe("layout emulation: repeats", repeat_cases)
