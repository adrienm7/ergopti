--- tests/unit/onboarding/wizard/test_wizard_commit_reload_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Finish Behaviour Tests, reload
--- DESCRIPTION:
--- Posts Finish to the real wizard over recording fakes and compares the order
--- of every side effect: validation, the folder and language published then
--- taken back on a refusal, the batch, the number row, the tap-hold import with
--- its navigation layer and timeout, and the reload that applies the answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.wizard_commit_mutation_fixture")

local TAP_HOLD = F.TAP_HOLD
local finish = F.finish
local TIMEOUT = F.TIMEOUT
local DONE = F.DONE
local with_keys = F.with_keys
local notice = F.notice

local function onboarding_tap_hold_import_cases_1()
	helpers.it("saves the keys beside the folder before the bridge runs, then reloads", function()
		with_keys()(function(ctx)
			helpers.assert_eq(ctx.lines("save"), { "save caps,tab " .. TAP_HOLD })
			helpers.assert_eq(ctx.lines("Imported"), { "success Imported 2 recommended tap-hold key(s)." })
			helpers.assert_eq(ctx.lines("notify"), { DONE })
			helpers.assert_eq(ctx.lines("layer"), {})
			helpers.assert_eq(ctx.save_request.path, TAP_HOLD)
			helpers.assert_eq(ctx.save_request.keys, { "caps", "tab" })
			helpers.assert_eq(ctx.save_request.backup_path:find(TAP_HOLD .. ".", 1, true), 1)
			local first = ctx.save_request.backup_path
			helpers.assert_contains(first, TAP_HOLD .. ".tap_holds-")
			local stamp = tonumber(first:match("%.tap_holds%-(%d+)%-1%.bak$"))
			helpers.assert_true(stamp ~= nil and math.abs(os.time() - stamp) < 60, first)
			local work = ctx.deferred[1]
			helpers.assert_eq(work.label, TIMEOUT)
			helpers.assert_eq(work.delay, 30)
			ctx.drain()
			ctx.run_deferred(TIMEOUT)
			helpers.assert_eq(ctx.drain(), {}, "a settled import has no timeout")
			ctx.open()
			finish(ctx)
			helpers.assert_true(ctx.save_request.backup_path:match("%-2%.bak$") ~= nil, "backups stay unique")
		end)
	end)

	helpers.it("imports into the running bridge and waits for its answer", function()
		with_keys(function(ctx) ctx.running = true end)(function(ctx)
			helpers.assert_eq(ctx.lines("import caps"), { "import caps,tab" })
			helpers.assert_eq(ctx.lines("save"), {})
			helpers.assert_eq(ctx.import_request.keys, { "caps", "tab" })
			helpers.assert_contains(ctx.import_request.backup_path, TAP_HOLD .. ".tap_holds-")
			helpers.assert_eq(ctx.lines("notify"), {})
			ctx.drain()
			ctx.import_done(true, "ready")
			helpers.assert_eq(ctx.drain(), { "success Imported 2 recommended tap-hold key(s).", DONE })
		end)
	end)

	helpers.it("saves to the file when the running bridge serves another folder", function()
		with_keys(function(ctx) ctx.running = true end, { config_dir = "/new/" })(function(ctx)
			helpers.assert_eq(ctx.lines("save"), { "save caps,tab " .. TAP_HOLD })
			helpers.assert_eq(ctx.lines("import caps"), {})
		end)
	end)

	for _, answer in ipairs({ false, 1 }) do
		helpers.it("treats a bridge answer " .. tostring(answer) .. " as a refusal", function()
			with_keys(function(ctx) ctx.running = true end)(function(ctx)
				ctx.drain()
				ctx.import_done(answer, "activation-failed")
				helpers.assert_eq(ctx.drain(), { "layer undo nil",
					"error The recommended tap-hold keys were not imported: activation-failed." })
				ctx.run_deferred("onboarding.notice")
				helpers.assert_eq(ctx.drain(), { notice("onboarding.error.tap_holds_import"), DONE })
			end)
		end)
	end

	for _, case in ipairs({
		{ "refuses", function() return false, "unsafe file" end, "unsafe file" },
		{ "answers no boolean", function() return 1, "odd" end, "odd" },
		{ "raises", function() error("disk", 0) end, "disk" },
	}) do
		helpers.it("says so when saving the keys " .. case[1], function()
			with_keys(function(ctx) ctx.save = case[2] end)(function(ctx)
				helpers.assert_eq(ctx.lines("not imported"),
					{ "error The recommended tap-hold keys were not imported: " .. case[3] .. "." })
				helpers.assert_eq(ctx.lines("notify"), {}, "the reload waits for the notice")
				ctx.run_deferred("onboarding.notice")
				helpers.assert_eq(ctx.lines("notify"), { DONE })
			end)
		end)
	end
end

local function onboarding_tap_hold_import_cases_2()
	for label, case in pairs({
		["cannot load"] = { function()
			local name = "keyboard.engine"
			package.loaded[name] = "broken"
		end, "the remap owner is unavailable: broken" },
		["cannot name its file"] = { function(ctx)
			ctx.commit = function() ctx.paths_error = "no folder"; return true end
		end, "the remap settings file cannot be resolved: no folder" },
	}) do
		helpers.it("refuses the import when the remap owner " .. label, function()
			with_keys(case[1])(function(ctx)
				helpers.assert_eq(ctx.lines("not imported"),
					{ "error The recommended tap-hold keys were not imported: " .. case[2] .. "." })
				helpers.assert_eq(ctx.lines("save"), {})
				helpers.assert_eq(ctx.lines("commit refused"), {})
				helpers.assert_eq(ctx.lines("import caps"), {})
			end)
		end)
	end

	helpers.it("goes on after the timeout and keeps the layer for keys that land late", function()
		with_keys(function(ctx) ctx.running, ctx.enters_layer = true, true end)(function(ctx)
			ctx.drain()
			ctx.run_deferred(TIMEOUT)
			helpers.assert_eq(ctx.drain(),
				{ "error The recommended tap-hold keys were not imported: no answer within 30 s." })
			ctx.run_deferred("onboarding.notice")
			helpers.assert_eq(ctx.drain(), { notice("onboarding.error.tap_holds_import_timeout"), DONE })
			ctx.import_done(true, "ready")
			helpers.assert_eq(ctx.drain(),
				{ "warn The tap-hold import answered after the wizard went on without it: ready." })
			ctx.import_done(false, "late failure")
			helpers.assert_eq(ctx.drain(), { "layer undo layer-receipt",
				"warn The tap-hold import answered after the wizard went on without it: late failure." })
			helpers.assert_eq(#ctx.deferred, 1, "one reload, never a second one")
		end)
	end)

	for _, answer in ipairs({ false, 1 }) do
		helpers.it("imports nothing when the timeout cannot be armed, answering " .. tostring(answer), function()
			with_keys(function(ctx)
				ctx.enters_layer = true
				ctx.defer = function(work) if work.label == TIMEOUT then return answer end end
			end)(function(ctx)
				helpers.assert_eq(ctx.lines("save"), {})
				helpers.assert_eq(ctx.lines("layer"), {})
				helpers.assert_eq(ctx.lines("error"), {
					"error The tap-hold import timeout could not be armed; the import is refused.",
					"error The recommended tap-hold keys were not imported: the import timeout could not be armed." })
				ctx.run_deferred("onboarding.notice")
				helpers.assert_eq(ctx.lines("alert"), { notice("onboarding.error.tap_holds_import") })
				helpers.assert_eq(ctx.lines("notify"), { DONE })
			end)
		end)
	end

	helpers.it("writes the navigation layer before the keys that enter it", function()
		with_keys(function(ctx) ctx.enters_layer = true end)(function(ctx)
			local order = {}
			for _, line in ipairs(ctx.log) do
				if line:match("^layer") or line:match("^save") then order[#order + 1] = line end
			end
			helpers.assert_eq(order, { "layer import /cfg/", "save caps,tab " .. TAP_HOLD })
			helpers.assert_eq(ctx.lines("notify"), { DONE })
		end)
	end)

	helpers.it("takes the layer back when the keys are refused", function()
		with_keys(function(ctx) ctx.enters_layer, ctx.save = true, function() return false, "x" end end)(function(ctx)
			helpers.assert_eq(ctx.lines("layer undo"), { "layer undo layer-receipt" })
		end)
	end)
end

local function onboarding_tap_hold_import_cases_3()
	for _, case in ipairs({
		{ "cannot be written", function(ctx) ctx.enters_layer, ctx.layer_fails = true, true end, nil },
		{ "owner raises", function(ctx) ctx.layer_error = "bad presets" end,
			"error The recommended navigation layer could not be imported: bad presets." },
	}) do
		helpers.it("says that a layer which " .. case[1] .. " is missing, then reloads", function()
			with_keys(case[2])(function(ctx)
				helpers.assert_eq(ctx.lines("navigation layer could"), { case[3] })
				helpers.assert_eq(ctx.lines("Imported"), { "success Imported 2 recommended tap-hold key(s)." })
				helpers.assert_eq(ctx.lines("notify"), {})
				ctx.run_deferred("onboarding.notice")
				helpers.assert_eq(ctx.lines("alert"), { notice("onboarding.error.nav_layer_import") })
				helpers.assert_eq(ctx.lines("notify"), { DONE })
			end)
		end)
	end
end

helpers.describe("onboarding tap-hold import", function()
	onboarding_tap_hold_import_cases_1()
	onboarding_tap_hold_import_cases_2()
	onboarding_tap_hold_import_cases_3()
end)
