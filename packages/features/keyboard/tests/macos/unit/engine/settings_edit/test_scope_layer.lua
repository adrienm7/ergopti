--- tests/unit/keyboard/engine/settings_edit/test_scope_layer.lua

--- ==============================================================================
--- MODULE: The Navigation Layer Beside A Remap Edit
--- DESCRIPTION:
--- Restoring the Tap-Holds may create the navigation layer's file, and undoing
--- that restore removes it. The file goes with the settings: made after the
--- backup and before the save, taken back before the user's rules are deployed
--- again, and handed to the caller only when the whole edit succeeded.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.settings_edit_fixture"] = nil
local Fixture = require("tests.support.keyboard.settings_edit_fixture")

local SCOPE_LAYER = "keyboard.engine.layers.scope_layer"
local BACKUP = "/remap/tap_hold.backup"
local RECEIPT = { fixture = "layer receipt" }

local function deploys(on_done)
	on_done(true, "ready")
	return true
end

local function loses_worker(on_done)
	on_done(false, "worker-lost")
	return true
end

--- Gives the desk a layer participant whose answers the test chooses.
--- @param desk table
--- @return table layer
local function use_layer(desk)
	local layer = { steps = {}, settled = {}, prepare_answer = { true }, restore_answer = { true }, imports = 0 }
	local function step(name)
		return function()
			layer.steps[#layer.steps + 1] = name
			local answer = layer[name .. "_answer"]
			if type(answer) == "function" then return answer() end
			return answer[1], answer[2]
		end
	end
	local participant = { prepare = step("prepare"), restore = step("restore"),
		settled = function(ok) layer.settled[#layer.settled + 1] = ok end, receipt = function() return layer.receipt end }
	package.loaded[SCOPE_LAYER] = {
		import = function() layer.imports = layer.imports + 1; return participant end,
		inverse = function(token) if token == RECEIPT then return participant end; return nil, "unknown receipt" end,
	}
	desk.plain = desk.plain or { save = desk.config.save_user_config, regenerate = desk.remap.regenerate }
	desk.config.save_user_config = function(...) layer.steps[#layer.steps + 1] = "save"; return desk.plain.save(...) end
	desk.remap.regenerate = function(...) layer.steps[#layer.steps + 1] = "deploy"; return desk.plain.regenerate(...) end
	return layer
end

--- Runs a body over a desk with such a layer.
local function with_layer(body)
	helpers.with_stub_scope({ SCOPE_LAYER }, function()
		Fixture.with_desk(function(desk) body(desk, use_layer(desk)) end)
	end)
end

--- Runs a body once per case, each with a layer of its own.
local function each_layer(cases, body)
	helpers.with_stub_scope({ SCOPE_LAYER }, function()
		Fixture.each(cases, function(desk, name, case) body(desk, use_layer(desk), name, case) end)
	end)
end

--- Restores the Tap-Holds.
--- @return any accepted, table received
local function restore_keys(desk)
	local on_done, received = desk.outcomes()
	return desk.remap.apply_scope({ scope = "tap_holds", mode = "recommended", backup_path = BACKUP }, on_done), received
end





helpers.describe("the navigation layer beside a remap edit", function()
	helpers.it("is made before the save and handed over with the success only", function()
		for name, receipt in pairs({ given = RECEIPT, absent = false }) do
			with_layer(function(desk, layer)
				layer.receipt = receipt or nil
				layer.prepare_answer = function()
					helpers.assert_eq(desk.files[BACKUP], Fixture.SOURCE, "the backup comes first")
					return true
				end
				desk.regenerate_answers = { deploys }
				local accepted, received = restore_keys(desk)
				helpers.assert_eq(accepted, true, name)
				Fixture.assert_outcome(received, receipt and { true, "ready", 2, RECEIPT } or { true, "ready", 2 }, name)
				helpers.assert_eq(layer.steps, { "prepare", "save", "deploy" }, name)
				helpers.assert_eq(layer.settled, { true }, name)
			end)
		end
	end)

	helpers.it("is taken back before the user's rules are deployed again", function()
		with_layer(function(desk, layer)
			layer.receipt = RECEIPT
			desk.regenerate_answers = { loses_worker, deploys }
			local accepted, received = restore_keys(desk)
			helpers.assert_eq(accepted, true)
			Fixture.assert_outcome(received, { false, "worker-lost", 2 })
			helpers.assert_eq(layer.steps, { "prepare", "save", "deploy", "save", "restore", "deploy" })
			helpers.assert_eq(layer.settled, { false })
		end)
	end)

	helpers.it("refuses the edit before any save when it cannot be made", function()
		local answers = {
			named = { { false, "layer folder is read-only" }, "layer folder is read-only" },
			unnamed = { { false }, "nav-layer-import-failed" },
			oddly_named = { { false, 7 }, "nav-layer-import-failed" },
			truthy = { { 1 }, "nav-layer-import-failed" },
			raised = { function() error("no preset") end, "nav-layer-import-failed" },
		}
		each_layer(answers, function(desk, layer, name, case)
			layer.prepare_answer = case[1]
			local accepted, received = restore_keys(desk)
			helpers.assert_eq(accepted, false, name)
			Fixture.assert_outcome(received, { false, case[2], 2 }, name)
			helpers.assert_eq(layer.steps, { "prepare", "restore" }, name)
			helpers.assert_eq(desk.remap.settings_pending(), false, name)
			helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings(), name)
		end)
	end)

	helpers.it("is taken back without a deploy when the save is refused", function()
		with_layer(function(desk, layer)
			desk.save_answers = { { false } }
			local accepted, received = restore_keys(desk)
			helpers.assert_eq(accepted, false)
			Fixture.assert_outcome(received, { false, "candidate-persistence-failed", 2 })
			helpers.assert_eq(layer.steps, { "prepare", "save", "restore" })
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)
end)

helpers.describe("a navigation layer still owed by a remap edit", function()
	helpers.it("stays owed while it cannot be taken back, at each step", function()
		local refusals = { ["layer in use"] = { false, "layer in use" }, ["no such volume"] = function() error("no such volume") end,
			["remains pending: 1"] = { 1 } }
		local starts = {
			prepare = { set = function(_, layer) layer.prepare_answer = { false, "no room" } end, reason = "no room", deploys = 0 },
			save = { set = function(desk) desk.save_answers = { { false } } end, reason = "candidate-persistence-failed", deploys = 0 },
			deploy = { set = function(desk) desk.regenerate_answers = { loses_worker, deploys } end, reason = "worker-lost", deploys = 2 },
			refused_deploy = { set = function(desk)
				desk.regenerate_answers = { function(on_done) on_done(false, "script-paused"); return false end }
			end, reason = "script-paused", deploys = 1 },
		}
		for fact, refusal in pairs(refusals) do
			each_layer(starts, function(desk, layer, name, start)
				layer.restore_answer = refusal
				start.set(desk, layer)
				local _, received = restore_keys(desk)
				Fixture.assert_outcome(received, { false, start.reason, 2 }, name)
				helpers.assert_eq(desk.remap.settings_pending(), true, name)
				helpers.assert_eq(desk.logged("error", "Remap scope", "navigation-layer inverse", fact), 1, name)
				helpers.assert_eq(desk.remap.retry_settings_recovery(), false, name)
				layer.restore_answer = { true }
				helpers.assert_eq(desk.remap.retry_settings_recovery(), true, name)
				helpers.assert_eq(desk.regenerations, start.deploys, name)
				helpers.assert_eq(#received, 1, name)
				helpers.assert_eq(layer.settled, { false }, name)
				helpers.assert_eq(desk.remap.snapshot_settings(), Fixture.user_settings(), name)
			end)
		end
	end)

	helpers.it("owes nothing twice when taking it back comes back into the retry", function()
		for name, answers in pairs({
			deployed = { loses_worker, deploys },
			never_deployed = { function(on_done) on_done(false, "script-paused"); return false end },
		}) do
			with_layer(function(desk, layer)
				local entered = false
				layer.restore_answer = function()
					if not entered then
						entered = true
						helpers.assert_eq(desk.remap.retry_settings_recovery(), true, name)
					end
					return true
				end
				desk.regenerate_answers = answers
				local expected = #answers
				local _, received = restore_keys(desk)
				helpers.assert_eq(#received, 1, name)
				helpers.assert_eq(received[1][1], false, name)
				helpers.assert_eq(desk.regenerations, expected, name .. ": the settled edit is not deployed again")
				helpers.assert_eq(desk.remap.settings_pending(), false, name)
			end)
		end
	end)

	helpers.it("is made only by the restore of the Tap-Holds", function()
		for _, request in ipairs({ { "tap_holds", "clear" }, { "shortcuts", "recommended" }, { "key_combinations", "recommended" } }) do
			with_layer(function(desk, layer)
				desk.regenerate_answers = { deploys }
				helpers.assert_true(desk.remap.apply_scope({ scope = request[1], mode = request[2], backup_path = BACKUP }))
				helpers.assert_eq(layer.imports, 0, request[1])
				helpers.assert_eq(layer.steps, { "save", "deploy" }, request[1])
			end)
		end
	end)
end)

helpers.describe("the navigation layer of a captured snapshot", function()
	helpers.it("goes with a captured snapshot when its receipt does", function()
		with_layer(function(desk, layer)
			desk.regenerate_answers = { deploys }
			local on_done, received = desk.outcomes()
			helpers.assert_true(desk.remap.restore_settings(Fixture.user_settings(), on_done, RECEIPT))
			Fixture.assert_outcome(received, { true, "ready", 0 })
			helpers.assert_eq(layer.steps, { "prepare", "save", "deploy" })
			local refused, second = desk.outcomes()
			helpers.assert_eq(desk.remap.restore_settings(Fixture.user_settings(), refused, { "forged" }), false)
			Fixture.assert_outcome(second, { false, "unknown receipt", 0 })
		end)
	end)
end)
