--- tests/unit/hotstrings/engine/expander/typing/test_magic_key_typing.lua

--- ==============================================================================
--- MODULE: Keymap Magic Key Typing
--- DESCRIPTION:
--- What the magic key and an end character give the user: the expansion, the
--- repeated letter, or the plain character once the typing delay has passed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local Keys = require("tests.support.hotstrings.keymap_sent_keys")
local it = helpers.it
local after, sent = Keys.after, Keys.sent

local STAR, SPACE, SHIFT = "\226\152\133", 49, { shift = true }

--- Registers mappings as the loaded hotstring files would.
local function add(w, trigger, output, options)
	w.keymap.add(trigger, output, options)
	w.keymap.sort_mappings()
end

--- A world whose magic key repeats, with that delay in seconds.
local function repeating(delay, body)
	World.with(function(w)
		w.keymap.set_repeat_feature_enabled(true)
		w.keymap.set_delay("STAR_TRIGGER", delay)
		body(w)
	end)
end

helpers.describe("keymap repeat key delay", function()
	it("repeats the letter up to the delay and not past it", function()
		repeating(0.5, function(w)
			w.type(" qu")
			local consumed, events = after(w, 0.5, STAR)
			helpers.assert_eq({ consumed, sent(events) }, { true, "u" })
			helpers.assert_eq(w.state.buffer, " quu")
			w.type(" qu")
			helpers.assert_eq(after(w, 0.6, STAR), false)
			helpers.assert_eq(w.state.buffer, " quu qu" .. STAR)
		end)
	end)

	it("never expires with a delay of zero", function()
		repeating(0, function(w)
			w.type(" qu")
			helpers.assert_eq(after(w, 2, STAR), true)
			helpers.assert_eq(w.state.buffer, " quu")
		end)
	end)

	it("treats a delay of zero as no limit, not as one second", function()
		repeating(1, function(w)
			w.type(" qu")
			helpers.assert_eq(after(w, 2, STAR), false)
		end)
	end)

	it("widens the delay for a magic key typed with Shift", function()
		repeating(0.5, function(w)
			w.type(" qu")
			helpers.assert_eq(after(w, 0.6, STAR, { flags = SHIFT }), true)
			helpers.assert_eq(w.state.buffer, " quu")
		end)
	end)

	it("applies the same delay once a star trigger has expired", function()
		repeating(0.5, function(w)
			add(w, "zu" .. STAR, "Zurich", { auto_expand = true })
			w.type(" zu")
			helpers.assert_eq(after(w, 0.5, STAR), true)
			helpers.assert_eq(w.state.buffer, " Zurich")
		end)
	end)
end)

helpers.describe("keymap switched off group", function()
	it("leaves a magic trigger of a disabled group typed as it is", function()
		World.with(function(w)
			w.keymap.set_group_context("towns")
			add(w, "zu" .. STAR, "Zurich", { auto_expand = true })
			w.type(" zu")
			w.state.groups.towns = { enabled = false }
			helpers.assert_eq(w.down(0, STAR), false)
			helpers.assert_eq(w.state.buffer, " zu" .. STAR)
			w.state.groups.towns.enabled = true
			w.type(" zu")
			helpers.assert_eq(w.down(0, STAR), true)
		end)
	end)
end)

--- A world whose magic key is the letter m, with « abm » expanding.
local function letter_magic(body, options)
	World.with(function(w)
		assert(w.keymap.set_trigger_char("m") == true)
		w.keymap.set_base_delay(0.5)
		w.keymap.set_delay("STAR_TRIGGER", 0.5)
		add(w, "ab" .. STAR, "bravo", options or { auto_expand = true })
		body(w)
	end)
end

helpers.describe("keymap capital magic key", function()
	it("expands the capitalized trigger typed with Shift", function()
		letter_magic(function(w)
			w.type(" AB")
			local consumed, events = w.down(0, "M", { flags = SHIFT })
			helpers.assert_eq({ consumed, sent(events) }, { true, "<<BRAVO" })
			helpers.assert_eq(w.state.buffer, " BRAVO")
		end)
	end)

	it("lets a longer literal trigger win over the capitalized magic one", function()
		letter_magic(function(w)
			add(w, "zabm", "yankee", { auto_expand = true })
			w.type(" ZAB")
			helpers.assert_eq(w.down(0, "M"), true)
			helpers.assert_eq(w.state.buffer, " YANKEE")
		end)
	end)

	it("keeps an ordinary capital when no trigger ends in it", function()
		letter_magic(function(w)
			w.type(" xy")
			helpers.assert_eq(w.down(0, "M"), false)
			helpers.assert_eq(w.state.buffer, " xyM")
		end)
	end)

	it("obeys the group switch of its mapping", function()
		World.with(function(w)
			assert(w.keymap.set_trigger_char("m") == true)
			w.keymap.set_group_context("towns")
			add(w, "ab" .. STAR, "bravo", { auto_expand = true })
			w.state.groups.towns = { enabled = false }
			w.type(" AB")
			helpers.assert_eq(w.down(0, "M"), false)
			helpers.assert_eq(w.state.buffer, " ABM")
		end)
	end)

	it("fires a literal trigger of a switched-on group that ends in the magic letter", function()
		World.with(function(w)
			assert(w.keymap.set_trigger_char("m") == true)
			w.keymap.set_group_context("towns")
			add(w, "cdm", "charlie", { auto_expand = true })
			w.state.groups.towns = { enabled = true }
			w.type(" cd")
			helpers.assert_eq(w.down(0, "m"), true)
			helpers.assert_eq(w.state.buffer, " charlie")
		end)
	end)

	it("fires the expansion its visible preview advertises, however late", function()
		--- Types « CDM » late over a literal trigger ending in the magic letter.
		local function late(visible, body)
			letter_magic(function(w)
				add(w, "cdm", "charlie", { auto_expand = true })
				w.answers.owns_visible_magic_action = visible
				w.type(" CD")
				body(w, after(w, 1, "M"))
			end)
		end
		late(true, function(w, consumed)
			helpers.assert_eq({ consumed, w.state.buffer }, { true, " CHARLIE" })
		end)
		late(false, function(w, consumed)
			helpers.assert_eq({ consumed, w.state.buffer }, { false, " CDM" })
		end)
	end)
end)

helpers.describe("keymap mask", function()
	it("repeats nothing after a star key a mask took", function()
		repeating(0, function(w)
			require("hotstrings.engine.expander.expander").expand_magic = function() return false, true end
			w.type(" qu")
			helpers.assert_eq(w.down(0, STAR), false)
			helpers.assert_eq(w.state.buffer, " qu" .. STAR)
		end)
	end)

	it("repeats nothing after a character a mask took", function()
		World.with(function(w)
			local Expander = require("hotstrings.engine.expander.expander")
			local asked = 0
			Expander.try_repeat_feature = function() asked = asked + 1 return true end
			Expander.is_mask_reason = function(reason) return reason == "mask" end
			Expander.expand_typed = function() return false, "mask" end
			w.type("a")
			helpers.assert_eq(w.down(0, "a"), false)
			helpers.assert_eq(asked, 0)
		end)
	end)
end)

helpers.describe("keymap dictionary correction", function()
	it("corrects the word before the end character it was typed with", function()
		World.with(function(w)
			local seen, applied
			require("dictionary.engine.dictionary_layer").correction_for = function(text, boundary, chars)
				seen = { text, chars }
				return "correction"
			end
			local Expander = require("hotstrings.engine.expander.expander")
			Expander.try_dictionary_correction = function(correction, chars)
				applied = { correction, chars }
				return true
			end
			w.type("teh")
			helpers.assert_eq(w.down(SPACE, " "), true)
			helpers.assert_eq(seen, { "teh", " " })
			helpers.assert_eq(applied, { "correction", " " })
		end)
	end)

	it("types the end character when the correction does not apply", function()
		World.with(function(w)
			require("dictionary.engine.dictionary_layer").correction_for = function() return "correction" end
			require("hotstrings.engine.expander.expander").try_dictionary_correction = function() return false end
			w.type("teh")
			helpers.assert_eq(w.down(SPACE, " "), false)
		end)
	end)
end)

helpers.describe("the abbreviation box of the hotstring editor", function()
	it("gets every key as typed, then the hotstring fires again elsewhere", function()
		World.with(function(w)
			add(w, "pex" .. STAR, "par exemple", { auto_expand = true })
			w.keymap.set_recording_field("hotstring_editor", true)
			for _, character in ipairs({ "p", "e", "x", STAR }) do
				local consumed, events = w.down(0, character)
				helpers.assert_eq({ consumed, sent(events) }, { false, "" }, character)
			end
			w.keymap.set_recording_field("hotstring_editor", false)
			w.type("pex")
			local consumed, events = w.down(0, STAR)
			helpers.assert_eq({ consumed, sent(events) }, { true, "<<<par exemple" })
		end)
	end)
end)
