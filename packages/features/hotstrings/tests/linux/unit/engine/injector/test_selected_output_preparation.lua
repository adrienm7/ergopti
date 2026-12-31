--- tests/unit/hotstrings/engine/injector/test_selected_output_preparation.lua

--- ==============================================================================
--- MODULE: Selected Output Preparation
--- DESCRIPTION:
--- Plays the route choice and the reversible clipboard preparation: what each
--- refusal prevents, what it undoes and what a prepared stage seals.
--- ==============================================================================
local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.selected_output_world")
local Errors = require("diagnostics._generated.adapter_errors")

--- Asserts that preparation fails and leaves a revoked stage behind.
local function refused(text, arrange, verify)
	World.with(text, function(world, stage)
		arrange(world, stage)
		helpers.assert_eq(stage.prepare(), false)
		local planned = world.counts.planned
		helpers.assert_eq(stage.prepare(), false, "a refused stage is never prepared again")
		helpers.assert_eq(world.counts.planned, planned)
		helpers.assert_eq(#world.runs, 0)
		if verify then verify(world) end
	end)
end

--- Retires only the live publication at one boundary; its cached seal stays.
local function retired_at(boundary)
	return function(world) world.on[boundary] = function() world.live = false end end
end

helpers.describe("selected output prepares one route once", function()
	for _, text in ipairs({ "ok", "snow" }) do
		helpers.it("refuses a second preparation of " .. text, function()
			World.with(text, function(world, stage)
				helpers.assert_true(stage.prepare())
				local planned = world.counts.planned
				helpers.assert_eq(stage.prepare(), false)
				helpers.assert_eq(world.counts.planned, planned)
			end)
		end)
	end
	helpers.it("refuses a preparation reentering the planner", function()
		World.with("ok", function(world, stage)
			local nested
			world.on["plan:ok"] = function() nested = stage.prepare() end
			helpers.assert_true(stage.prepare())
			helpers.assert_eq(nested, false)
			helpers.assert_eq(world.counts.planned, 1)
		end)
	end)
	helpers.it("refuses a route whose retained plan is gone", function()
		refused("ok", function(world) world.no_view = true end)
	end)
	helpers.it("refuses a clipboard route without a layout cohort to seal", function()
		refused("snow", function(world) world.no_cohort = true end, function(world)
			helpers.assert_eq(world.clip, nil)
		end)
	end)
	helpers.it("refuses a native route retired while planning", function()
		refused("ok", retired_at("plan:ok"))
	end)
end)

helpers.describe("selected output reserves the clipboard under admission", function()
	helpers.it("hands no private text to a clipboard stage once retired at the key lookup", function()
		refused("snow", retired_at("paste_keycode"), function(world)
			helpers.assert_eq(world.clip, nil)
		end)
	end)
	helpers.it("never prepares a clipboard stage retired during its construction", function()
		refused("snow", retired_at("new_paste_stage"), function(world)
			helpers.assert_eq(world.counts.clip_prepare, 0)
			helpers.assert_true(world.counts.clip_close >= 1)
		end)
	end)
	helpers.it("restores the clipboard when its preparation is refused", function()
		refused("snow", function(world) world.clip_prepares = false end, function(world)
			helpers.assert_true(world.counts.clip_close >= 1)
		end)
	end)
	helpers.it("refuses a clipboard retired during its preparation", function()
		refused("snow", retired_at("clip_prepare"), function(world)
			helpers.assert_true(world.counts.clip_close >= 1)
		end)
	end)
	helpers.it("gives the clipboard stage a live admission, not the cached seal", function()
		World.with("snow", function(world, stage)
			helpers.assert_true(stage.prepare())
			helpers.assert_eq(world.clip.text, "snow")
			helpers.assert_true(world.clip.admission())
			world.live = false
			helpers.assert_eq(world.clip.admission(), false)
		end)
	end)
	helpers.it("retires a clipboard route when the layout it was sealed on changes", function()
		World.with("snow", function(world, stage)
			helpers.assert_true(stage.prepare())
			helpers.assert_true(stage.payload().ok)
			helpers.assert_true(world.checked_receipts[#world.checked_receipts] == world.seal_receipt)
		end)
	end)
end)

helpers.describe("selected output seals a native plan", function()
	--- Returns the failure of the plan seal after `arrange`, during the payload.
	local function seal_failure(arrange)
		local outcome
		World.with("ok", function(world, stage)
			helpers.assert_true(stage.prepare())
			world.on.native = function()
				arrange(world)
				local ok, failure = pcall(world.plan.seal)
				outcome = { ok = ok, failure = failure }
			end
			stage.payload()
		end)
		return outcome
	end
	helpers.it("passes on the cached authority alone", function()
		local outcome = seal_failure(function(world) world.live = false end)
		helpers.assert_true(outcome.ok, tostring(outcome.failure))
	end)
	helpers.it("raises the bare stale publication reason once the seal is refused", function()
		local outcome = seal_failure(function(world) world.sealed = false end)
		helpers.assert_eq(outcome.ok, false)
		helpers.assert_eq(outcome.failure, Errors.PROGRAMMABLE_PUBLICATION_STALE)
	end)
end)
