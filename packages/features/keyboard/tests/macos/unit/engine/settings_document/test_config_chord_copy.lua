--- tests/unit/keyboard/engine/settings_document/test_config_chord_copy.lua

--- ==============================================================================
--- MODULE: Copying The Taps Of The Combinations To Their Chords
--- DESCRIPTION:
--- The copy is prepared from the config.toml on disk and published only over the
--- bytes it was prepared from: what it plans, what it skips and says, and each
--- refusal with the reason its caller shows.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.settings_document.settings_world")

local TAP_HOLD, CONFIG = World.TAP_HOLD, World.CONFIG
local WRITER = "core.text.engine.toml_codec.writer"
local ACTIONS = { { id = "none" }, { id = "copy" }, { id = "sticky_shift" } }
local SOURCE = "[mod_combos.config.escape_then_tab]\ntap = \"copy\"\n"

--- The message a call raises, without its place.
local function raised(run, ...)
	local ok, err = pcall(run, ...)
	helpers.assert_eq(ok, false)
	return (tostring(err):gsub("^.-:%d+: ", ""))
end

--- Runs a body with a writer that answers as told.
local function with_writer(writer, body)
	local kept = package.loaded[WRITER]
	package.loaded[WRITER] = writer
	local ok, err = pcall(body)
	package.loaded[WRITER] = kept
	if not ok then error(err, 0) end
end

local function prepare_cases()
	helpers.it("plans the chord of each tap over the exact bytes it read", function()
		World.with(nil, SOURCE, function(world)
			local plan = world.config.prepare_copy_taps_to_chords(World.COMBOS, ACTIONS, TAP_HOLD)
			helpers.assert_eq({ plan.path, plan.config_path, plan.changes, plan.skipped, plan.expected_source },
				{ TAP_HOLD, CONFIG, 1, {}, { status = "ok", content = SOURCE } })
			helpers.assert_eq(plan.mod_combos_config, { esc_tab = { tap = "copy", hold = "none", combo = "copy" } })
			helpers.assert_eq(plan.settings, { simultaneous_threshold_ms = 100, combo_symmetric = false })
			helpers.assert_contains(plan.candidate, 'combo = "copy"')
			helpers.assert_eq({ world.writes, World.said(world) }, { {}, {} })
		end)
	end)

	helpers.it("plans nothing over an absent file, and says which tap no chord runs", function()
		World.with(nil, nil, function(world)
			local plan = world.config.prepare_copy_taps_to_chords(World.COMBOS, ACTIONS, TAP_HOLD)
			helpers.assert_eq({ plan.changes, plan.expected_source }, { 0, { status = "absent" } })
			world.files[CONFIG] = "[mod_combos.config.escape_then_tab]\ntap = \"sticky_shift\"\n"
			plan = world.config.prepare_copy_taps_to_chords(World.COMBOS, ACTIONS, TAP_HOLD)
			helpers.assert_eq({ plan.changes, World.said(world, "warn") }, { 0, {
				"warn karabiner Pair 'escape_then_tab' tap 'sticky_shift' cannot run as a chord — its chord is left as it is." } })
		end)
	end)

	helpers.it("stops on a file it cannot read, or an action the build does not have", function()
		World.with(nil, SOURCE, function(world)
			local prepare = world.config.prepare_copy_taps_to_chords
			helpers.assert_eq(raised(prepare, World.COMBOS, { { id = "none" } }, TAP_HOLD),
				"chord source contains an unadmitted action")
			world.unreadable[CONFIG] = "error"
			helpers.assert_eq(raised(prepare, World.COMBOS, ACTIONS, TAP_HOLD), "fresh chord source could not be read")
			world.unreadable = {}
			local files = require("core.fs.adapters.file_system")
			local read = files.read_with_status
			files.read_with_status = function() return nil, "ok" end
			local message = raised(prepare, World.COMBOS, ACTIONS, TAP_HOLD)
			files.read_with_status = read
			helpers.assert_eq(message, "fresh chord source could not be read")
		end)
	end)

	helpers.it("stops with the writer's reason when the candidate is not prepared", function()
		World.with(nil, SOURCE, function(world)
			local witness = { status = "ok", content = SOURCE }
			for _, case in ipairs({
				{ { false, "twin", "text", witness }, "twin" }, { { true, "no text", nil, witness }, "no text" },
				{ { true, "no witness", "text" }, "no witness" },
				{ { false, nil, "text", witness }, "chord source preparation refused" },
			}) do
				with_writer({ prepare_batch = function() return table.unpack(case[1], 1, 4) end }, function()
					helpers.assert_eq(raised(world.config.prepare_copy_taps_to_chords, World.COMBOS, ACTIONS, TAP_HOLD), case[2])
				end)
			end
		end)
	end)
end

local function publish_cases()
	local PLAN = { path = TAP_HOLD, config_path = CONFIG, expected_source = { status = "ok", content = SOURCE }, candidate = "new" }

	--- Publishes the plan through a writer whose publication answers as told.
	local function publish(world, answer, admission, refusals)
		local seen, result = nil, nil
		local calls = 0
		with_writer({
			write_refusal = function(path)
				calls = calls + 1
				return path == CONFIG and refusals and refusals[calls] or nil
			end,
			publish_if_unchanged = function(...) seen = table.pack(...) return answer(...) end,
		}, function() result = table.pack(world.config.publish_copy_taps_to_chords(PLAN, TAP_HOLD, admission)) end)
		return result, seen
	end

	helpers.it("answers the receipt of the exact publication", function()
		World.with(nil, SOURCE, function(world)
			local result, seen = publish(world, function() return true end)
			helpers.assert_eq({ result[1], result[2], result[3] }, { true, nil,
				{ path = CONFIG, source = PLAN.expected_source, candidate = "new", verify_absence = true } })
			helpers.assert_eq({ seen[1], seen[2], seen[4], seen[5] }, { CONFIG, "new", PLAN.expected_source })
			helpers.assert_true(seen[3] == require("core.fs.adapters.file_system"))
			local function cleanup() end
			result = publish(world, function() return true, nil, cleanup end)
			helpers.assert_true(result[1] == true and result[3].publication_cleanup == cleanup)
			result = publish(world, function() return true, nil, "not a cleanup" end)
			helpers.assert_nil(result[3].publication_cleanup)
		end)
	end)

	helpers.it("answers why it was not published, with the cleanup it owes", function()
		World.with(nil, SOURCE, function(world)
			local function cleanup() end
			for _, case in ipairs({ { function() return false, "busy" end, "busy" }, { function() return 1, "busy" end, "busy" },
				{ function() error("disk gone", 0) end, "disk gone" },
				{ function() return false, "half done", cleanup end, "half done", true } }) do
				local result = publish(world, case[1])
				helpers.assert_eq({ result[1], result[2] }, { false, case[2] })
				if case[3] then helpers.assert_true(result[3].publication_cleanup == cleanup)
				else helpers.assert_nil(result[3]) end
			end
		end)
	end)

	helpers.it("admits the publication only while the file and the caller do", function()
		World.with(nil, SOURCE, function(world)
			local function admitted(admission, refusals)
				local verdict
				publish(world, function(...) verdict = select(6, ...)() return true end, admission, refusals)
				return verdict
			end
			helpers.assert_eq({ admitted(), admitted(function() return true end), admitted(function() return 1 end),
				admitted(function() return false end) }, { true, true, false, false })
			helpers.assert_eq({ admitted(nil, { "closed" }), admitted(nil, { nil, "closed" }) }, { false, false })
		end)
	end)

	helpers.it("raises on another route, no plan or a criterion that cannot run", function()
		World.with(nil, SOURCE, function(world)
			local run = world.config.publish_copy_taps_to_chords
			helpers.assert_eq({ raised(run, PLAN, "/elsewhere/tap_hold.toml"), raised(run, nil, nil), raised(run, "plan", nil),
				raised(run, PLAN, TAP_HOLD, "yes") }, { "chord copy route changed", "chord copy route changed",
				"chord copy route changed", "chord copy admission must be a function" })
		end)
	end)
end

helpers.describe("Chord copy: the plan (config-chord-copy)", prepare_cases)
helpers.describe("Chord copy: the publication (config-chord-copy)", publish_cases)
