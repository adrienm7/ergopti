--- tests/unit/keyboard/engine/generator/test_tap_dance_rules.lua

--- ==============================================================================
--- MODULE: Tap Dance In Generated Karabiner Rules
--- DESCRIPTION:
--- Generates the rules of a key with a tap dance, plays every scenario of the
--- cross-driver corpus on them through the pinned Karabiner model, and compares
--- what an application reads with what the shared decision machine decides at
--- the same instants: the same taps, in the same order around the other keys,
--- under the same held modifiers. What Karabiner decides at another instant is
--- pinned apart, below.
--- ==============================================================================

local helpers = require("tests.helpers")
local Model = require("tests.support.karabiner_model")
local TOKEN = "0123456789abcdef0123456789abcdef"
local TERM_MS = 200

helpers.with_fresh_modules({ "keyboard.engine.runtime.generator", "core.fs.adapters.file_system", "core.logger.engine.logger" }, function()
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	local Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
	local Machine = require("tap_hold.engine.tap_dance")
	local Defaults = require("keyboard.engine.runtime.defaults")
	local FIELDS = Defaults.tap_dance_fields
	local TAP_MIN_MS = Defaults.tap_min_duration_ms

	-- One digit per tap, one modifier per hold, so an emission names its slot.
	local actions = { { id = "none", label = "None", karabiner_to = {} } }
	for count = 1, FIELDS.max_count do
		actions[#actions + 1] = { id = "tap_" .. count, label = "Tap " .. count,
			karabiner_to = { { key_code = tostring(count) } } }
	end
	local HOLD_KEYS = { "left_shift", "left_control", "left_option", "right_option", "right_control" }
	for count = 1, FIELDS.max_count do
		actions[#actions + 1] = { id = "hold_" .. count, label = "Hold " .. count,
			karabiner_to = { { key_code = HOLD_KEYS[count] } } }
	end
	-- The pair shared_file.toml [tap_dance.superseded_by] names, typing the same digits.
	actions[#actions + 1] = { id = "copy", label = "Copy", karabiner_to = { { key_code = "1" } } }
	actions[#actions + 1] = { id = "cut", label = "Cut", karabiner_to = { { key_code = "2" } } }
	actions[#actions + 1] = { id = "escape_tap", label = "Escape", karabiner_to = { { key_code = "escape" } } }
	actions[#actions + 1] = { id = "layer", label = "Navigation", karabiner_to = {
		{ set_variable = { name = "layer_active", value = 1 } },
	}, karabiner_to_after_key_up = { { set_variable = { name = "layer_active", value = 0 } } } }

	local function key_def(key)
		return { id = key, label = key, from = { key_code = key, modifiers = { optional = { "any" } } } }
	end

	--- Generates the rules of some keys and starts the model on them.
	--- @param config table Key id → binding, as config.lua hands it.
	--- @param order table Key ids in catalogue order.
	--- @param lone_ms number|nil The lone modifier tap window.
	--- @param pair table|nil { first, second, tap = action id }, one key combination.
	--- @return table engine
	local function engine_of(config, order, lone_ms, pair)
		local definitions = {}
		for _, key in ipairs(order) do definitions[#definitions + 1] = key_def(key) end
		local built, err = Generator.build_karabiner_json({
			tap_hold_config = config, mod_combos_config = pair and { pair = { combo = "none", tap = pair.tap, hold = "none" } } or {},
			tap_hold_timeout_ms = TERM_MS,
			simultaneous_threshold_ms = 100, combo_symmetric = false, lone_modifier_tap_max_ms = lone_ms or 0,
		}, actions, definitions, pair and { { id = "pair", label = "Pair", from = { simultaneous = {
			{ key_code = pair[1] }, { key_code = pair[2] } }, modifiers = { optional = { "any" } } } } } or {}, {}, helpers.driver_root() .. "keyboard/data/", TOKEN)
		helpers.assert_nil(err)
		return Model.new(built.profiles[1].complex_modifications.rules, {
			variables = { [Generator.mode_variable_name(TOKEN)] = 1 },
		})
	end

	--- What an application reads: each key with the modifiers held under it.
	--- @param engine table
	--- @return table
	local function typed(engine)
		local out = {}
		local marker = require("platform.input.keycodes.core").CONTEXT_MENU_KARABINER_NAME
		for _, event in ipairs(engine:emissions()) do
			if event.key_code and not Model.MODIFIER_KEY_CODES[event.key_code] and event.key_code ~= "vk_none"
				and event.key_code ~= marker and not event.key_code:match("^f%d+$") then
				local flags = {}
				for flag in pairs(event.flags) do flags[#flags + 1] = flag end
				table.sort(flags)
				out[#out + 1] = event.key_code .. (#flags > 0 and "+" .. table.concat(flags, "+") or "")
			end
		end
		return out
	end

	--- Releases a key as Karabiner judges it: a lone tap only within its timeout.
	--- @param engine table
	--- @param key string
	--- @param manipulator table|nil The one that took the press.
	--- @param held_ms number
	local function release(engine, key, manipulator, held_ms)
		local parameters = manipulator and manipulator.parameters or {}
		local timeout = parameters["basic.to_if_alone_timeout_milliseconds"] or TERM_MS
		engine:up(key, held_ms < timeout)
	end





	-- ==============================
	-- ==============================
	-- ======= 1/ The corpus ========
	-- ==============================
	-- ==============================

	-- The scenarios Karabiner cannot play as written, each with why.
	local NOT_PLAYED = {
		cancel_releases_a_hold = "a suspension stops the lease, which releases the whole keyboard",
		cancel_in_the_gap_drops_the_pending_tap = "a suspension stops the lease, which releases the whole keyboard",
		at_once_auto_repeat_runs_the_tap_again_and_ends_the_dance = "macOS repeats the key Karabiner holds down",
		a_press_of_exactly_the_term_is_still_a_tap = "to_if_alone excludes its timeout itself, for every macOS key",
		a_press_alone_past_the_term_still_taps = "to_if_alone excludes its timeout itself; played just before it below",
		a_count_after_an_early_one_still_waits = "no shipped pair has a third tap that supersedes; the machine alone counts it",
		a_long_press_without_hold_still_counts_a_tap = "its one timer ends the dance; pinned below",
	}

	--- The key that plays a scenario: a typing key when another key types its
	--- tap, a deletion key when its taps run at once, CapsLock otherwise.
	local function key_of(dance)
		if dance.at_once then return "delete_or_backspace" end
		return dance.interrupt == "tap" and "spacebar" or "caps_lock"
	end

	--- The binding of a scenario, and the same dance for the machine.
	local function binding_of(dance)
		local binding = { tap = "tap_1", hold = "none" }
		local spec = { taps = {}, holds = {}, term_ms = TERM_MS, interrupt = dance.interrupt, at_once = dance.at_once,
			max_count = FIELDS.max_count, lone_tap_ms = dance.lone_tap_ms, tap_min_ms = 0 }
		local same = {}
		for _, count in ipairs(dance.same_hold or {}) do same[count] = true end
		for _, count in ipairs(dance.taps) do
			binding[FIELDS.taps[count]], spec.taps[count] = "tap_" .. count, "tap_" .. count
		end
		for _, count in ipairs(dance.holds) do
			local hold = "hold_" .. (same[count] and 1 or count)
			if count == 1 then binding.hold = hold else binding[FIELDS.holds[count]] = hold end
			spec.holds[count] = hold
		end
		-- An early count is one whose later taps supersede it: Copy, then Cut.
		if dance.early then
			spec.early = { [1] = true }
			binding.tap, binding[FIELDS.taps[2]] = "copy", "cut"
		end
		-- The brush: only a hold taken at key-down has one (generator.lua).
		if dance.interrupt == "hold" then spec.tap_min_ms = TAP_MIN_MS end
		return binding, spec
	end

	--- Plays the presses of a scenario on the machine and on the model.
	--- @return table expected, table actual
	local function play(case)
		local dance = case.dance
		local key = key_of(dance)
		local binding, spec = binding_of(dance)
		local engine = engine_of({ [key] = binding }, { key }, dance.lone_tap_ms)
		local machine, shape = Machine.new(spec), Machine.shape(spec)
		local expected, holding = {}, nil
		local function decided(decisions)
			for _, decision in ipairs(decisions) do
				if decision.kind == "tap" then
					local slot, times = Machine.tap_plan(shape, decision.count)
					for _ = 1, times do expected[#expected + 1] = tostring(slot) end
				elseif decision.kind == "hold" then
					holding = HOLD_KEYS[tonumber(spec.holds[decision.count]:match("%d+$"))]
				else
					holding = nil
				end
			end
		end
		-- The machine is told each deadline as it falls, whatever the steps say.
		local function machine_at(now)
			while machine:deadline() and machine:deadline() <= now do decided(machine:tick(machine:deadline())) end
		end
		local others, down_at, taken = 0, nil, nil
		local function model_at(now) engine:advance(now - engine.now) end
		for _, step in ipairs(case.steps) do
			local op, now = step[1], step[2]
			machine_at(now)
			model_at(now)
			if op == "down" and not down_at then
				decided(machine:down(now))
				taken, down_at = engine:down(key), now
			elseif op == "up" then
				decided(machine:up(now))
				release(engine, key, taken, now - down_at)
				down_at = nil
			elseif op == "other_down" then
				others = others + 1
				local letter = ("abcdef"):sub(others, others)
				decided(machine:other_down(now))
				expected[#expected + 1] = letter .. (holding and "+" .. holding or "")
				engine:down(letter)
				engine:up(letter, true)
			end
		end
		local last = case.steps[#case.steps][2] + 10 * TERM_MS
		-- A key the scenario leaves down comes up at once: only its release is missing.
		if down_at then
			local now = case.steps[#case.steps][2] + 1
			machine_at(now)
			model_at(now)
			decided(machine:up(now))
			release(engine, key, taken, now - down_at)
		end
		machine_at(last)
		model_at(last)
		return expected, typed(engine), engine
	end

	helpers.describe("the macOS tap dance decides as the shared machine", function()
		local corpus
		local fh = assert(io.open(helpers.driver_root() .. "../_shared/tests/corpus/tap_dance/vectors.json", "r"))
		corpus = require("core.fs.adapters.json_codec").decode(fh:read("*a"))
		fh:close()
		local played = 0
		for _, case in ipairs(corpus.cases) do
			if case.is_dance and not NOT_PLAYED[case.id] then
				played = played + 1
				helpers.it("tap-dance-rules " .. case.id, function()
					local expected, actual, engine = play(case)
					helpers.assert_eq(actual, expected)
					helpers.assert_eq(engine:pressed(), {}, "nothing stays held")
				end)
			end
		end
		helpers.it("tap-dance-rules plays every dance of the corpus but the named ones", function()
			local excluded = 0
			for _ in pairs(NOT_PLAYED) do excluded = excluded + 1 end
			local dances = 0
			for _, case in ipairs(corpus.cases) do if case.is_dance then dances = dances + 1 end end
			helpers.assert_eq(played, dances - excluded)
			helpers.assert_true(played > 0)
		end)
	end)





	-- =======================================
	-- =======================================
	-- ======= 2/ What is Karabiner's ========
	-- =======================================
	-- =======================================

	local DOUBLE = FIELDS.taps[2]
	local AFTER_ONE = FIELDS.holds[2]

	--- Presses and releases a key, `held_ms` later.
	local function tap(engine, key, held_ms)
		local taken = engine:down(key)
		engine:advance(held_ms)
		release(engine, key, taken, held_ms)
	end

	helpers.describe("the instants of the macOS tap dance", function()
		local SHIFT = { tap = "tap_1", hold = "hold_1", [DOUBLE] = "tap_2", [AFTER_ONE] = "hold_1" }

		helpers.it("tap-dance-instants a lone tap runs two terms after its key-down, never before", function()
			local engine = engine_of({ left_shift = SHIFT }, { "left_shift" })
			tap(engine, "left_shift", 80)
			engine:advance(2 * TERM_MS - 80 - 1)
			helpers.assert_eq(typed(engine), {})
			engine:advance(1)
			helpers.assert_eq(typed(engine), { "1" })
		end)

		helpers.it("tap-dance-instants a tap the next ones supersede runs at its release (tap-dance-early)", function()
			local config = { tap = "copy", hold = "hold_1", [DOUBLE] = "cut", [AFTER_ONE] = "hold_1" }
			local engine = engine_of({ left_shift = config }, { "left_shift" })
			tap(engine, "left_shift", 80)
			helpers.assert_eq(typed(engine), { "1" }, "Copy waits for nothing")
			engine:advance(60)
			tap(engine, "left_shift", 60)
			helpers.assert_eq(typed(engine), { "1", "2" }, "and Cut runs at the second release")
			engine:advance(10 * TERM_MS)
			helpers.assert_eq(typed(engine), { "1", "2" })
			-- A slot that does not supersede it makes the first tap wait again.
			engine = engine_of({ left_shift = { tap = "copy", hold = "hold_1", [DOUBLE] = "cut", [AFTER_ONE] = "hold_1",
				[FIELDS.taps[3]] = "tap_3" } }, { "left_shift" })
			tap(engine, "left_shift", 80)
			helpers.assert_eq(typed(engine), {})
			engine = engine_of({ left_shift = { tap = "copy", hold = "hold_1", [DOUBLE] = "cut", [AFTER_ONE] = "hold_2" } },
				{ "left_shift" })
			tap(engine, "left_shift", 80)
			helpers.assert_eq(typed(engine), {}, "nor does another hold after it")
		end)

		helpers.it("tap-dance-instants a second press counts for one term after the release, and not later", function()
			local engine = engine_of({ left_shift = SHIFT }, { "left_shift" })
			tap(engine, "left_shift", 100)
			engine:advance(TERM_MS)
			tap(engine, "left_shift", 60)
			engine:advance(10 * TERM_MS)
			helpers.assert_eq(typed(engine), { "2" })
			engine:clear()
			tap(engine, "left_shift", 100)
			engine:advance(TERM_MS + 1)
			tap(engine, "left_shift", 60)
			engine:advance(10 * TERM_MS)
			helpers.assert_eq(typed(engine), { "1", "1" }, "two lone taps, neither lost")
		end)

		helpers.it("tap-dance-instants Shift is down from the key-down, on both presses", function()
			local engine = engine_of({ left_shift = SHIFT }, { "left_shift" })
			engine:down("left_shift")
			helpers.assert_eq(engine:pressed(), { left_shift = true })
			engine:down("a")
			engine:up("a", true)
			engine:up("left_shift", false)
			engine:advance(10 * TERM_MS)
			helpers.assert_eq(typed(engine), { "a+left_shift" }, "Shift typing a capital taps nothing")
			helpers.assert_eq(engine:pressed(), {})
		end)

		helpers.it("tap-dance-instants a tap then Shift and a letter runs the tap, bare, before the letter", function()
			local engine = engine_of({ left_shift = SHIFT }, { "left_shift" })
			tap(engine, "left_shift", 80)
			engine:advance(60)
			engine:down("left_shift")
			engine:advance(50)
			engine:down("a")
			helpers.assert_eq(typed(engine), { "1", "a+left_shift" })
		end)

		helpers.it("tap-dance-instants a press alone just inside the lone tap window still taps once", function()
			local engine = engine_of({ left_shift = SHIFT }, { "left_shift" }, 500)
			tap(engine, "left_shift", 499)
			engine:advance(10 * TERM_MS)
			helpers.assert_eq(typed(engine), { "1" })
		end)

		helpers.it("tap-dance-instants a press without a hold ends the dance on its timer", function()
			local engine = engine_of({ caps_lock = { tap = "tap_1", hold = "none", [DOUBLE] = "tap_2" } }, { "caps_lock" })
			local taken = engine:down("caps_lock")
			engine:advance(2 * TERM_MS)
			helpers.assert_eq(typed(engine), { "1" }, "the machine waits for the release; Karabiner has one timer")
			release(engine, "caps_lock", taken, 2 * TERM_MS)
			engine:advance(10 * TERM_MS)
			helpers.assert_eq(typed(engine), { "1" })
		end)

		helpers.it("tap-dance-instants a deletion key repeats while it is held", function()
			local engine = engine_of({ delete_or_backspace = { tap = "tap_1", hold = "none", [DOUBLE] = "tap_2" } },
				{ "delete_or_backspace" })
			engine:down("delete_or_backspace")
			helpers.assert_eq(engine:held(), { ["1"] = true })
			helpers.assert_eq(typed(engine), { "1" })
		end)

		helpers.it("tap-dance-instants a key ruled before the dance key types after its pending tap", function()
			local engine = engine_of({ escape = { tap = "escape_tap", hold = "none" }, left_shift = SHIFT },
				{ "escape", "left_shift" })
			tap(engine, "left_shift", 80)
			engine:down("escape")
			helpers.assert_eq(typed(engine), { "1", "escape" })
		end)

		helpers.it("tap-dance-instants a modifier key given only a double tap stays that modifier", function()
			local engine = engine_of({ left_shift = { tap = "none", hold = "none", [DOUBLE] = "tap_2" } }, { "left_shift" })
			engine:down("left_shift")
			engine:down("a")
			helpers.assert_eq(typed(engine), { "a+left_shift" })
			engine:up("a", true)
			engine:up("left_shift", false)
			tap(engine, "left_shift", 60)
			engine:advance(60)
			tap(engine, "left_shift", 60)
			engine:advance(10 * TERM_MS)
			helpers.assert_eq(typed(engine), { "a+left_shift", "2" })
		end)

		helpers.it("tap-dance-instants a pair struck under the key is its use: no tap of it follows", function()
			local engine = engine_of({ caps_lock = { tap = "tap_1", hold = "hold_2", [DOUBLE] = "tap_2", [AFTER_ONE] = "hold_2" } },
				{ "caps_lock", "escape" }, nil, { "caps_lock", "escape", tap = "tap_4" })
			engine:down("caps_lock")
			engine:advance(60)
			engine:down("escape")
			engine:advance(60)
			engine:up("escape", true)
			engine:advance(60)
			engine:up("caps_lock", true)
			engine:advance(10 * TERM_MS)
			helpers.assert_eq(typed(engine), { "4" })
			helpers.assert_eq(engine:pressed(), {})
		end)

		helpers.it("tap-dance-instants a layer held after a tap is released with its key", function()
			local engine = engine_of({ caps_lock = { tap = "tap_1", hold = "hold_1", [AFTER_ONE] = "layer" } }, { "caps_lock" })
			tap(engine, "caps_lock", 60)
			engine:advance(60)
			local layer = require("keyboard.adapters.karabiner.lease_contract").runtime_variable_name("layer_active", TOKEN)
			engine:down("caps_lock")
			helpers.assert_eq(engine:variable(layer), 1)
			engine:advance(3 * TERM_MS)
			engine:up("caps_lock", false)
			helpers.assert_eq(engine:variable(layer), 0)
			engine:advance(10 * TERM_MS)
			helpers.assert_eq(typed(engine), {})
		end)
	end)

	helpers.describe("the generated tap-dance rules", function()
		helpers.it("tap-dance-graph the field check accepts the deployed thresholds, the lone tap window included", function()
			local engine = engine_of({ left_shift = { tap = "tap_1", hold = "hold_1", [DOUBLE] = "tap_2",
				[AFTER_ONE] = "hold_1" } }, { "left_shift" }, 500)
			local Check = require("diagnostics.engine.field_check.tap_hold_thresholds")
			local result = Check.compare({ profiles = { { complex_modifications = { rules = engine.rules } } } },
				{ left_shift = { id = "left_shift", ms = Generator.last_tap_timeouts().left_shift, term_ms = TERM_MS } },
				require("keyboard.adapters.karabiner.lease_contract").MANAGED_TAG_LABEL)
			helpers.assert_eq(result, { checked = 2, mismatches = {} })
			helpers.assert_eq(Generator.last_tap_waits(), { left_shift = 2 * TERM_MS })
		end)

		helpers.it("tap-dance-graph a key without a slot is generated as before", function()
			local with = engine_of({ left_shift = { tap = "tap_1", hold = "hold_1" } }, { "left_shift" })
			local without = engine_of({ left_shift = { tap = "tap_1", hold = "hold_1", [DOUBLE] = "none" } }, { "left_shift" })
			helpers.assert_eq(without.rules, with.rules)
			tap(with, "left_shift", 80)
			helpers.assert_eq(typed(with), { "1" }, "its tap runs at the release")
		end)

		helpers.it("tap-dance-graph every variable, in expressions too, belongs to the lease", function()
			local engine = engine_of({ left_shift = { tap = "tap_1", hold = "hold_1", [DOUBLE] = "tap_2" } }, { "left_shift" })
			local expressions = 0
			local function walk(value)
				if type(value) ~= "table" then return end
				for _, text in ipairs({ value.name or "", value.expression or "" }) do
					if type(text) == "string" then
						for name in text:gmatch("[%w_]*ke_held_[%w_]*") do
							helpers.assert_true(name:match("^ergopti_ke_held_.*_" .. TOKEN .. "$") ~= nil, name)
							if text == value.expression then expressions = expressions + 1 end
						end
					end
				end
				for _, nested in pairs(value) do walk(nested) end
			end
			walk(engine.rules)
			helpers.assert_true(expressions > 0)
		end)
	end)
end)
