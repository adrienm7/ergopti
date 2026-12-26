--- tests/unit/layouts/engine/test_game_keys_focus_layouts.lua

--- ==============================================================================
--- MODULE: Game Keys Focus, the session layout it gives and takes back
--- DESCRIPTION:
--- A game changes the layout of the whole session, so the user's own must come
--- back whatever happened in between: a chat opened over a switch, a refusal
--- that arrives late, a desktop that does not say which layout is active. Which
--- session layouts count as QWERTY, and which one is nearest to US, is decided
--- here by name; a wrong answer leaves a game's keys at the wrong place.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.layouts.game_focus_world")

local choice = World.choice

--- The id a choice function answers over a list of layout ids.
local function picked(name, ids)
	local Focus = World.build()
	local choices = {}
	for index, id in ipairs(ids) do choices[index] = choice(id) end
	local found = Focus[name]({ choices = function() return choices end })
	return found and found.id
end

local function names_cases()
	helpers.it("takes the layouts with QWERTY letters and refuses each variant without them", function()
		local Focus = World.build()
		for _, id in ipairs({ "us", "XKB:US", "xkb:us+intl", "us(altgr-intl)", "us+", "it(fur)", "latam", "in", "ph" }) do
			helpers.assert_eq(Focus.is_qwerty(id), true, id)
		end
		for _, id in ipairs({ "us(dvorak)", "us(dvorak-intl)", "us(colemak)", "us(colemak_dh)", "us(workman)", "us(bepo)",
			"us(ergopti)", "us(azerty)", "us(qwertz)", "us(neo)", "us(neo2)", "us(norman)", "us(carpalx)", "us(halmak)",
			"tr(f)", "tr(mac_f)", "xkb:us+dvorak", "fr", "de", "", "us intl", "xkb:", "12" }) do
			helpers.assert_eq(Focus.is_qwerty(id), false, id)
		end
		helpers.assert_eq(Focus.is_qwerty(nil), false)
		helpers.assert_eq(Focus.is_qwerty(12), false)
	end)

	helpers.it("prefers each QWERTY layout over the one farther from US, whichever is listed first", function()
		local order = { "us", "gb", "ie", "au", "ca", "es", "latam", "it", "pt", "br", "nl", "dk", "no", "se", "fi", "is",
			"ee", "lv", "lt", "pl", "ro", "tr", "jp", "kr", "cn", "tw", "in", "za", "nz", "ph" }
		for index = 1, #order - 1 do
			local near, far = order[index], order[index + 1]
			helpers.assert_eq(picked("qwerty_choice", { far, near }), near)
			helpers.assert_eq(picked("qwerty_choice", { near, far }), near)
			helpers.assert_eq(picked("qwerty_choice", { far, near .. "(intl)" }), near .. "(intl)",
				"a variant is still nearer than the next layout")
		end
	end)

	helpers.it("prefers a plain layout to its variant, and the first of two variants", function()
		helpers.assert_eq(picked("qwerty_choice", { "us(intl)", "us" }), "us")
		helpers.assert_eq(picked("qwerty_choice", { "us", "us(intl)" }), "us")
		helpers.assert_eq(picked("qwerty_choice", { "xkb:us+intl", "xkb:us" }), "xkb:us", "as GNOME names them")
		helpers.assert_eq(picked("qwerty_choice", { "us(intl)", "us(mac)" }), "us(intl)")
		helpers.assert_eq(picked("qwerty_choice", { "fr", "us(dvorak)" }), nil)
	end)

	helpers.it("finds the installed Ergopti layout by its name, in any case", function()
		helpers.assert_eq(picked("installed_choice", { "fr", "xkb:fr+Ergopti_v2", "fr(ergopti)" }), "xkb:fr+Ergopti_v2")
		helpers.assert_eq(picked("installed_choice", { "fr", "us" }), nil)
		local Focus = World.build()
		helpers.assert_eq(Focus.installed_choice({ choices = function() return { { label = "?" }, choice("ergopti") } end }).id,
			"ergopti", "an entry without an id is passed over")
	end)

	helpers.it("answers no layout on a desktop that lists none", function()
		local Focus = World.build()
		for _, name in ipairs({ "installed_choice", "qwerty_choice" }) do
			helpers.assert_eq(Focus[name](nil), nil)
			helpers.assert_eq(Focus[name]({}), nil)
		end
	end)
end

local function reason_cases()
	helpers.it("names the missing QWERTY layout only when the session lists layouts without one", function()
		local reason = "platform_reason.game_chat_no_qwerty_layout"
		local Focus, world = World.build({ choices = { choice("fr", true) } })
		helpers.assert_eq(Focus.no_qwerty_reason(), reason)
		world.choices = { choice("fr", true), choice("gb") }
		helpers.assert_eq(Focus.no_qwerty_reason(), nil)
		world.choices = {}
		helpers.assert_eq(Focus.no_qwerty_reason(), nil, "nothing listed: nothing known to be missing")
		world.switcher = nil
		helpers.assert_eq(Focus.no_qwerty_reason(), nil, "no switcher on this desktop")
		Focus._reset_for_test()
		helpers.assert_eq(Focus.no_qwerty_reason(), nil, "nothing started")
	end)

	helpers.it("reads what a route needs from the emulation and the active layout", function()
		local Focus, world = World.build()
		local function caps(app)
			local found, mode, settings = Focus.caps(app)
			helpers.assert_true(settings == world.settings, "the settings read are answered")
			return tostring(found.installed_layout) .. " " .. tostring(found.game) .. " " .. mode
		end
		helpers.assert_eq(caps("Game"), "true true emulation")
		helpers.assert_eq(caps("editor"), "true false emulation")
		world.emulation = { active = true, ergopti = false }
		helpers.assert_eq(caps("game"), "false true emulation", "the emulated layout is not what Ergopti types")
		world.emulation = { active = false, ergopti = true }
		helpers.assert_eq(caps("game"), "true true system")
		world.choices = { choice("fr"), choice("fr(ergopti)", true) }
		helpers.assert_eq(caps("game"), "true true installed")
		world.emulation = nil
		helpers.assert_eq(caps("game"), "false true installed")
		world.choices = { choice("fr", true) }
		world.emulation = { active = true, ergopti = true }
		helpers.assert_eq(caps("game"), "false true emulation", "no Ergopti layout listed")
		local given = { choice = "letters", apps = {} }
		local found, _, settings = Focus.caps("game", given)
		helpers.assert_eq(found.game, false, "settings already read are not read again")
		helpers.assert_true(settings == given)
	end)
end

local function switch_cases()
	helpers.it("gives the user's own layout back after a QWERTY and an Ergopti switch", function()
		local Focus, world = World.build()
		Focus.on_focus("game")
		world.listed(true)
		helpers.assert_eq(world.take(), "refresh game:true hide select:us look:game:game")
		world.answer(true)
		World.tap(Focus, "Enter")
		helpers.assert_eq(world.take(), "show select:fr(ergopti) key_changed look:game:chat")
		helpers.assert_eq(Focus.passes_through(), true)
		world.answer(true)
		World.tap(Focus, "Escape")
		helpers.assert_eq(world.take(), "hide select:us key_changed look:game:game",
			"decided against the user's AZERTY, not the Ergopti layout now active")
		helpers.assert_eq(Focus.passes_through(), false)
		world.answer(true)
		Focus.on_focus("editor")
		helpers.assert_eq(world.take(), "game:false hide select:fr look:editor:none")
		world.answer(true)
		Focus.on_focus("other")
		helpers.assert_eq(world.take(), "game:false look:other:none", "the layout is given back once")
	end)

	helpers.it("closes the log line of each switch it opens", function()
		local Focus, world = World.build()
		World.enter(Focus, world, "game")
		world.answer(true)
		Focus.on_focus("editor")
		world.answer(true)
		helpers.assert_eq(world.lines, { "info", "info", "start", "success", "info", "start", "success" },
			"the start, then each change of mode with its switch")
	end)

	helpers.it("remembers the layout the user moved to between two games", function()
		local Focus, world = World.build()
		World.enter(Focus, world, "game")
		world.answer(true)
		Focus.on_focus("editor")
		world.answer(true)
		world.choices = { choice("fr"), choice("de", true), choice("us") }
		Focus.on_focus("game")
		world.answer(true)
		world.take()
		Focus.on_focus("editor")
		helpers.assert_eq(world.take(), "game:false hide select:de look:editor:none")
		helpers.assert_eq(world.errors, 0)
		world.answer(false)
		helpers.assert_eq(world.errors, 1, "a layout not given back is reported")
		helpers.assert_eq(Focus.passes_through(), false)
	end)

	helpers.it("selects nothing twice while the game stays in front", function()
		local Focus, world = World.build()
		World.enter(Focus, world, "game")
		world.answer(true)
		Focus.refresh()
		helpers.assert_eq(world.take(), "game:true look:game:game")
		World.tap(Focus, "Enter")
		world.take()
		world.answer(true)
		helpers.assert_eq(Focus.passes_through(), true, "the desktop took the installed layout")
		Focus.refresh()
		helpers.assert_eq(world.take(), "game:true look:game:chat")
		helpers.assert_eq(Focus.passes_through(), true, "the installed layout still types")
	end)

	helpers.it("gives a QWERTY layout of the user's own back after a chat, once", function()
		local Focus, world = World.build({ choices = { choice("gb", true), choice("us"), choice("fr(ergopti)") } })
		World.enter(Focus, world, "game")
		World.tap(Focus, "Enter")
		world.answer(true)
		world.take()
		World.tap(Focus, "Escape")
		helpers.assert_eq(world.take(), "hide select:gb key_changed look:game:game", "not the US layout, which is nearer")
		world.answer(true)
		Focus.on_focus("editor")
		helpers.assert_eq(world.take(), "game:false hide look:editor:none")
		helpers.assert_eq(world.errors, 0)
	end)
end

local function refusal_cases()
	helpers.it("types through the emulation again when the desktop refuses the Ergopti layout", function()
		local Focus, world = World.build({ choices = { choice("fr", true), choice("fr(ergopti)") } })
		World.enter(Focus, world, "game")
		helpers.assert_eq(Focus.passes_through(), false)
		World.tap(Focus, "Enter")
		helpers.assert_eq(Focus.passes_through(), true)
		world.answer(false)
		helpers.assert_eq(Focus.passes_through(), false)
		helpers.assert_eq(world.errors, 1)
	end)

	-- A refresh of the same game used to take the refused layout for the active
	-- one: the chat then typed the user's own layout, with Ergopti off.
	helpers.it("keeps typing through the emulation when the game is decided again after a refusal", function()
		local Focus, world = World.build({ choices = { choice("fr", true), choice("fr(ergopti)") } })
		World.enter(Focus, world, "game")
		World.tap(Focus, "Enter")
		world.answer(false)
		Focus.refresh()
		helpers.assert_eq(Focus.passes_through(), false)
	end)

	helpers.it("ignores a refusal that arrives after another layout was chosen", function()
		local Focus, world = World.build({ choices = { choice("fr", true), choice("fr(ergopti)") } })
		World.enter(Focus, world, "game")
		World.tap(Focus, "Enter")
		world.choices = { choice("fr", true), choice("fr(ergopti_v2)") }
		Focus.refresh()
		helpers.assert_eq(world.pending[2].id, "fr(ergopti_v2)")
		world.answer(false)
		helpers.assert_eq(Focus.passes_through(), true, "the refusal is of the layout no longer wanted")
	end)
end

local function unknown_cases()
	helpers.it("leaves a session alone when it cannot say which layout to give back", function()
		local Focus, world = World.build({ choices = { choice("fr"), choice("us") } })
		World.enter(Focus, world, "game")
		helpers.assert_eq(#world.pending, 0)
		Focus.on_focus("editor")
		helpers.assert_eq(world.take(), "game:false hide look:editor:none")
	end)

	helpers.it("still lets the installed layout type a chat there", function()
		local Focus, world = World.build({ choices = { choice("fr"), choice("fr(ergopti)") } })
		World.enter(Focus, world, "game")
		World.tap(Focus, "Enter")
		helpers.assert_eq(world.take(), "show select:fr(ergopti) key_changed look:game:chat")
		helpers.assert_eq(Focus.passes_through(), true)
		Focus.on_focus("editor")
		helpers.assert_eq(Focus.passes_through(), false, "the emulation types again outside the game")
	end)

	helpers.it("switches nothing over a layout that already has QWERTY letters", function()
		local Focus, world = World.build({ choices = { choice("fr"), choice("gb", true), choice("us") } })
		World.enter(Focus, world, "game")
		helpers.assert_eq(#world.pending, 0)
	end)

	helpers.it("keeps the layout of a chat whose game keeps its letters", function()
		local Focus, world = World.build({ settings = { choice = "physical", apps = { game = "letters" } } })
		World.enter(Focus, world, "game")
		world.answer(true)
		World.tap(Focus, "Enter")
		helpers.assert_eq(world.take(), "show select:fr key_changed look:game:chat")
		helpers.assert_eq(Focus.passes_through(), false)
	end)

	helpers.it("gives the user's layout back in a chat whose route cannot be read", function()
		local Focus, world = World.build()
		World.enter(Focus, world, "game")
		world.answer(true)
		world.broken.emulation = true
		World.tap(Focus, "Enter")
		helpers.assert_eq(world.take(), "show select:fr key_changed look:game:chat")
		helpers.assert_eq(world.errors, 1)
	end)

	helpers.it("follows the focus without a switcher", function()
		local Focus, world = World.build()
		world.switcher = nil
		Focus.on_focus("game")
		helpers.assert_eq(world.take(), "game:true hide look:game:game")
		World.tap(Focus, "Enter")
		helpers.assert_eq(world.take(), "show key_changed look:game:chat")
	end)

	helpers.it("forgets the layout to give back when the switcher is gone", function()
		local Focus, world = World.build()
		World.enter(Focus, world, "game")
		local switcher = world.switcher
		world.switcher = nil
		Focus.on_focus("editor")
		helpers.assert_eq(world.take(), "game:false hide look:editor:none")
		world.switcher = switcher
		Focus.refresh()
		helpers.assert_eq(world.take(), "game:false look:editor:none")
	end)
end

helpers.describe("game keys focus: the names of the session layouts", names_cases)
helpers.describe("game keys focus: what the menu and the routes read", reason_cases)
helpers.describe("game keys focus: the session layout over a game", switch_cases)
helpers.describe("game keys focus: a layout the desktop refuses", refusal_cases)
helpers.describe("game keys focus: sessions that say less", unknown_cases)
