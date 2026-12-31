--- common/tests/lua/dictionary/word_owner_models_contract.lua

--- ==============================================================================
--- MODULE: Words Owner Next-Word Models Contract (Shared)
--- DESCRIPTION:
--- What macOS and Linux do with the next-word models the user keeps
--- (dictionary/engine/word_owner.lua), over a recorded engine, disk and loop:
--- a model is read once its words are loaded, one after the other, a refusal
--- says why and waits for another file, and the sentence typed is read on a
--- loop turn of its own, never on the key.
--- ==============================================================================

local Recorder = require("tests.lua.dictionary.recorder")
local Fixture = require("tests.lua.dictionary.word_owner_fixture")

local initialized, run_loop, calls_of = Fixture.initialized, Fixture.run_loop, Fixture.calls_of

--- An owner whose `codes` have their words and their model on this computer, following them all.
local function following(codes)
	local owner, world = initialized(codes)
	for _, code in ipairs(codes) do
		world.models[code] = "/models/" .. code
		world.files["/models/" .. code] = code .. " model"
	end
	owner.follow(codes, {}, codes)
	return owner, world
end

local function register_reading(helpers)
	local eq = helpers.assert_eq
	helpers.it("reads a model kept once its words are loaded, on turns of its own", function()
		local _, world = following({ "fr" })
		eq({ calls_of(world, "add_model"), world.models_synced }, { {}, { { "fr" } } }, "the words come first")
		run_loop(world)
		eq(calls_of(world, "add_model"), { { "fr", "fr model" } })
		eq({ world.lines[#world.lines - 1], world.lines[#world.lines] }, {
			"start dictionary.words Reading the next-word model of fr…",
			"success dictionary.words Next-word model of fr read in 7 ms." })
	end)

	helpers.it("says which models are on this device, for the menu", function()
		local owner, world = following({ "fr" })
		eq({ owner.model_stored("fr"), owner.model_stored("en") }, { true, false })
		world.models.fr = nil
		eq(owner.model_stored("fr"), false, "a model deleted is no longer here")
	end)

	helpers.it("reads the models one after the other, none left behind", function()
		local _, world = following({ "fr", "en" })
		world.slices = 2
		run_loop(world)
		eq(calls_of(world, "add_model"), { { "fr", "fr model" }, { "en", "en model" } })
	end)

	helpers.it("says why a model is refused, and reads another file of it", function()
		local owner, world = following({ "fr" })
		world.model_refusal = "a next-word model of format 1, this version reads format 3"
		run_loop(world)
		eq(world.lines[#world.lines], "error dictionary.words The next-word model of fr was not read: "
			.. "a next-word model of format 1, this version reads format 3.")
		owner.follow({ "fr" }, {}, { "fr" })
		run_loop(world)
		eq(#calls_of(world, "add_model"), 1, "the same file is not read again")
		world.model_refusal, world.files["/models/fr"] = nil, "newer model"
		world.model_arrived("fr")
		run_loop(world)
		eq(calls_of(world, "add_model")[2], { "fr", "newer model" })
		eq(world.lines[#world.lines], "success dictionary.words Next-word model of fr read in 7 ms.")
	end)

	helpers.it("names a model it cannot read, and leaves a model no longer kept", function()
		local owner, world = following({ "fr", "en" })
		world.files["/models/en"] = nil
		run_loop(world)
		helpers.assert_true(Recorder.take(world.lines)[1] ~= nil, "the words and the model of fr were told")
		eq(calls_of(world, "add_model"), { { "fr", "fr model" } })
		owner.follow({ "fr", "en" }, {}, { "en" })
		eq(calls_of(world, "remove_model"), { { "fr" } })
		eq(world.models_synced[#world.models_synced], { "en" })
	end)
end

local function register_preparing(helpers)
	local eq = helpers.assert_eq
	helpers.it("reads the sentence typed on a later turn, once a model is read", function()
		local owner, world = initialized({ "fr" })
		world.suggest = { "peux" }
		owner.best_ending("pe", "je pe", "normal")
		eq(#world.deferred, 0, "no model, nothing to read")
		world.models.fr, world.files["/models/fr"] = "/models/fr", "fr model"
		owner.follow({ "fr" }, {}, { "fr" })
		run_loop(world)
		owner.best_ending("pe", "je pe", "normal")
		owner.best_ending("pe", "je pe", "normal")
		eq({ #world.deferred, calls_of(world, "prepare_next") }, { 1, {} }, "never on the key, and once for one text")
		run_loop(world)
		eq(calls_of(world, "prepare_next"), { { "je pe" } })
		owner.learn("je peux")
		run_loop(world)
		eq(calls_of(world, "prepare_next")[2], { "je peux " }, "a word learned, the next one is read after it")
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("words owner: next-word models", function()
		register_reading(helpers)
		register_preparing(helpers)
	end)
end
