--- tests/unit/dictionary/test_learned_layer.lua

--- ==============================================================================
--- MODULE: Dictionary Layer (macOS) — The Words The User Types Often
--- DESCRIPTION:
--- The layer teaches a word nothing corrected where learning is allowed, never
--- elsewhere; it leaves the user's own words alone, offers them first and keeps the
--- word whose correction Backspace took back. They start on a timer turn of their own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.dictionary_layer_fixture")
local Learned = require("tests.lua.dictionary.learned_double")
local Recorder = require("tests.lua.dictionary.recorder")

local CHARSET = helpers.shared("dictionary/data/charset.txt")

--- A started layer over a fresh memory, in a field that may teach.
local function loaded(settings, learnable)
	local owner = Learned.fresh(CHARSET)
	local layer, world = Fixture.started(settings, function(world) world.learnable = learnable ~= false end)
	return layer, owner, world
end

helpers.describe("dictionary layer (macOS) and the words typed often", function()
	helpers.it("learns a word nothing corrects, then leaves it alone and offers it first", function()
		local layer, owner = loaded()
		helpers.assert_eq(Fixture.results(layer.correction_for("my zorblax", true, " ")), { n = 2, nil, "no_correction" })
		layer.correction_for("my zorblax", true, " ")
		helpers.assert_eq(owner.owns("zorblax"), true)
		owner.keep("tres")
		helpers.assert_eq(Fixture.results(layer.correction_for("my tres", true, " ")), { n = 2, nil, "learned" })
		owner.keep("pourquimoi")
		helpers.assert_eq(layer.completion_for("pourq", true).output, "pourquimoi")
	end)

	helpers.it("types no word the user never wants", function()
		local layer, owner = loaded()
		owner.bring("!très")
		helpers.assert_eq(Fixture.results(layer.correction_for("il est tres", true, " ")), { n = 2, nil, "no_correction" })
		owner.allow("très")
		helpers.assert_eq(layer.correction_for("il est tres", true, " ").output, "très")
	end)

	helpers.it("learns for the completions alone too, and nothing once both switches are off", function()
		local layer, owner = loaded({ correct = "off", completion = true })
		helpers.assert_eq(Fixture.results(layer.correction_for("my zorblax", true, " ")), { n = 2, nil, "off" })
		layer.correction_for("my zorblax", true, " ")
		helpers.assert_eq(#owner.list(), 1)
		layer.configure({ correct = "off", completion = false })
		layer.correction_for("my wibbly", true, " ")
		layer.correction_for("my wibbly", true, " ")
		helpers.assert_eq(#owner.list(), 1)
	end)

	helpers.it("learns nothing once its own switch is off", function()
		local layer, owner = loaded({ correct = "auto", completion = true, learn = false })
		layer.correction_for("my zorblax", true, " ")
		layer.correction_for("my zorblax", true, " ")
		helpers.assert_eq(owner.list(), {})
	end)

	helpers.it("learns nothing where learning is not allowed", function()
		local layer, owner = loaded(nil, false)
		layer.correction_for("my zorblax", true, " ")
		layer.correction_for("my zorblax", true, " ")
		layer.undone("tres")
		helpers.assert_eq(owner.list(), {})
	end)

	helpers.it("keeps the word whose correction was taken back", function()
		local layer, owner = loaded()
		helpers.assert_eq(layer.correction_for("il est tres", true, " ").output, "très")
		helpers.assert_eq(owner.list(), {}, "a word corrected teaches nothing")
		layer.undone("tres")
		helpers.assert_eq(#owner.list(), 1)
	end)

	helpers.it("starts with the driver, on a timer turn of its own", function()
		local events, started, listener = {}, nil, nil
		Recorder.with_modules({
			["dictionary.engine.layer_ports"] = false,
			["dictionary.engine.dictionary_layer"] = {
				mark_ready = function() events[#events + 1] = "layer ready" end,
				forgotten = function(word) events[#events + 1] = "forgotten " .. tostring(word) end,
			},
			["dictionary.engine.learned_ports"] = { sealed_file = function(limits) return { times = limits.times } end },
			["dictionary.engine.learned_start"] = false,
			["dictionary.engine.learned_owner"] = {
				init = function(ports) events[#events + 1] = "learned " .. ports.file.times end,
				follow = function(fn) listener = fn end,
			},
			["core.events.timer_scheduler"] = { after = function(_, fn) started = fn; return {}, true end },
		}, function()
			require("dictionary.engine.layer_ports").mark_ready()
			helpers.assert_eq(events, { "layer ready" })
			started()
			listener("zorblax", false)
			listener("wibbly", true)
			listener(nil, false)
		end)
		helpers.assert_eq(events, { "layer ready", "learned 2", "forgotten zorblax", "forgotten nil" })
	end)
end)
