--- tests/unit/shortcuts/keyboard/test_keyboard_slots_withdrawals.lua

--- ==============================================================================
--- MODULE: Keyboard Slots, A Claim Overtaken While It Is Made (Linux)
--- DESCRIPTION:
--- A claim or a queued run that a collaborator overtakes (the capture changes
--- hands, a gate stops answering, a reader is retired) runs nothing, swallows
--- no key and consults nothing further.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.keyboard_slots_fixture")
local Writer = require("core.text.engine.toml_codec.writer")

local SLOT = "physical_ctrl_alt_KeyA"
local CAPTURE = "layouts.adapters.xkb_capture"
local STAR_SOURCE = "shortcuts.engine.star_key_source"
local KNOWN = { none = true, select_line = true, script_reload = true, open_hotstrings_editor = true }

--- The slot fixture with the native source, the ★ key and a parameter guard added.
--- @param rows table slot -> action.
--- @param body function Receives (Shortcuts, seen).
local function with_module(rows, body)
	Fixture.with_module(Fixture.toml(rows), {}, function(Shortcuts, seen)
		local restore = helpers.keep_loaded({ CAPTURE, STAR_SOURCE })
		seen.fired, seen.queue, seen.guard, seen.source_reads, seen.star_reads = {}, {}, true, 0, 0
		package.loaded[CAPTURE] = { source_generation = function()
			seen.source_reads = seen.source_reads + 1
			return 3
		end }
		package.loaded[STAR_SOURCE] = {
			source = function()
				seen.star_reads = seen.star_reads + 1
				return { generation = 1, status = "ready", candidates = { { code = "KeyJ", native_code = 36,
					identity = "evdev:36", text = "★", native_text = "★", direct = true, dead = false } } }
			end,
			known_codes = function() return { KeyJ = true } end,
		}
		seen.catalogue.is_assignable = function(id) return KNOWN[id] == true end
		seen.catalogue.capture_parameter_delivery_guard = function() return function() return seen.guard end end
		seen.catalogue.execute_action = function(action) seen.fired[#seen.fired + 1] = action end
		seen.gates = function() return { master = true, paused = false, inhibited = false } end
		seen.opts = function(extra)
			local opts = { admission = seen.gates,
				defer = function(fn) seen.queue[#seen.queue + 1] = fn return true end }
			for key, value in pairs(extra or {}) do opts[key] = value end
			return opts
		end
		local ok, err = pcall(body, Shortcuts, seen)
		restore()
		if not ok then error(err, 0) end
	end)
end

local function star() return { physical = true, code = 36, key = "★", mods = { meta = true } } end
local function chord() return { physical = true, code = 30, key = "a", mods = { ctrl = true } } end
local function ctrl_alt() return { physical = true, code = 30, key = "a", mods = { ctrl = true, alt = true } } end

--- Takes the configuration and gives it straight back: what was claimed before is stale.
local function change_hands(Shortcuts)
	local owner = {}
	assert(Shortcuts.acquire_configuration(owner))
	assert(Shortcuts.release_configuration(owner))
end

local function claims(Shortcuts, press, opts)
	local consumed, slot = Shortcuts.consume(press, opts)
	return { consumed, slot }
end

helpers.describe("keyboard claim: overtaken while it is made", function()
	helpers.it("keyboard-withdrawn: a parameter read that takes the configuration ends the claim there", function()
		for at = 1, 30 do
			with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
				local reads, after = 0, nil
				local asked = 0
				seen.catalogue.capture_parameter_delivery_guard = function()
					return function()
						reads = reads + 1
						if reads == at then
							change_hands(Shortcuts)
							after = { asked = asked, source = seen.source_reads }
						end
						return true
					end
				end
				local opts = seen.opts({ admission = function() asked = asked + 1 return seen.gates() end })
				Shortcuts.consume(ctrl_alt(), opts)
				if seen.queue[1] then seen.queue[1]() end
				if after then
					helpers.assert_eq({ asked, seen.source_reads }, { after.asked, after.source }, "read " .. at)
				end
			end)
		end
	end)

	helpers.it("keyboard-withdrawn: a parameter guard of a retired claim is not consulted", function()
		with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
			local consulted = 0
			seen.catalogue.capture_parameter_delivery_guard = function()
				change_hands(Shortcuts)
				return function() consulted = consulted + 1 return true end
			end
			helpers.assert_eq(claims(Shortcuts, ctrl_alt(), seen.opts()), { false })
			helpers.assert_eq(consulted, 0)
		end)
	end)

	helpers.it("keyboard-withdrawn: the ★ gates are not asked for a claim already retired", function()
		with_module({}, function(Shortcuts, seen)
			seen.catalogue.capture_parameter_delivery_guard = function()
				change_hands(Shortcuts)
				return function() return true end
			end
			local asked = 0
			local opts = seen.opts({ admission = function() asked = asked + 1 return seen.gates() end })
			helpers.assert_eq(claims(Shortcuts, star(), opts), { false })
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("keyboard-withdrawn: a configuration taken while the ★ slot is resolved claims nothing", function()
		with_module({}, function(Shortcuts, seen)
			local asked = 0
			local opts = seen.opts({ admission = function()
				asked = asked + 1
				if asked == 2 then change_hands(Shortcuts) end
				return seen.gates()
			end })
			helpers.assert_eq(claims(Shortcuts, star(), opts), { false })
			helpers.assert_eq(#seen.queue, 0)
		end)
	end)

end)

helpers.describe("keyboard claim: what withdraws it before it swallows a key", function()
	helpers.it("keyboard-withdrawn: a pause reader that takes the configuration swallows no key", function()
		for name, case in pairs({ star = { {}, star }, physical = { { [SLOT] = "select_line" }, ctrl_alt } }) do
			with_module(case[1], function(Shortcuts, seen)
				local opts = seen.opts({ pause_epoch = function() change_hands(Shortcuts) return 1 end })
				helpers.assert_eq(claims(Shortcuts, case[2](), opts), { false }, name)
				helpers.assert_eq(#seen.queue, 0, name)
			end)
		end
	end)

	helpers.it("keyboard-withdrawn: a configuration that changes the parameters while it loads keeps no key", function()
		with_module({ [SLOT] = "none" }, function(Shortcuts, seen)
			local read = Writer.read_classified
			Writer.read_classified = function(path, ...)
				if path == seen.path then seen.guard = false end
				return read(path, ...)
			end
			helpers.assert_eq(claims(Shortcuts, ctrl_alt(), seen.opts()), { false })
		end)
	end)

	helpers.it("keyboard-withdrawn: a press no slot can name reads no configuration", function()
		for name, press in pairs({ ["no logical key"] = { mods = { ctrl = true } },
			["empty key"] = { key = "", mods = { ctrl = true } },
			["unlisted physical key"] = { physical = true, code = 999999, mods = { ctrl = true } } }) do
			with_module({ primary_a = "select_line" }, function(Shortcuts, seen)
				local reads, read = 0, Writer.read_classified
				Writer.read_classified = function(path, ...)
					if path == seen.path then reads = reads + 1 end
					return read(path, ...)
				end
				helpers.assert_eq(claims(Shortcuts, press, seen.opts()), { false }, name)
				helpers.assert_eq(reads, 0, name)
			end)
		end
	end)
end)

helpers.describe("keyboard claim: only a function answers for the gates and the pause", function()
	helpers.it("keyboard-withdrawn: a callable table is not a pause reader nor a gate reader", function()
		local function callable(answer) return setmetatable({}, { __call = answer }) end
		for name, extra in pairs({
			pause = { pause_epoch = callable(function() return 1 end) },
			gates = { admission = callable(function() return { master = true, paused = false, inhibited = false } end) },
		}) do
			with_module({ primary_a = "select_line" }, function(Shortcuts, seen)
				helpers.assert_eq(claims(Shortcuts, chord(), seen.opts(extra)), { false }, name)
				helpers.assert_eq(#seen.queue, 0, name)
			end)
		end
	end)

	helpers.it("keyboard-withdrawn: gates that answer nothing refuse the chord without raising", function()
		with_module({ primary_a = "select_line" }, function(Shortcuts, seen)
			local opts = seen.opts({ admission = function() return nil end })
			helpers.assert_eq(claims(Shortcuts, chord(), opts), { false })
		end)
	end)

	helpers.it("keyboard-withdrawn: a retired pause reader is no longer consulted", function()
		with_module({ primary_a = "select_line" }, function(Shortcuts, seen)
			local reads = 0
			local opts = seen.opts({ pause_epoch = function() reads = reads + 1 return 1 end })
			helpers.assert_eq((Shortcuts.consume(chord(), opts)), true)
			local before = reads
			opts.pause_epoch = function() return 1 end
			seen.queue[1]()
			helpers.assert_eq(reads, before)
			helpers.assert_eq(seen.fired, {})
		end)
	end)
end)

--- Claims the ★ slot, then answers its gates with `answer(read)` during the run.
local function star_run(answer, body)
	with_module({}, function(Shortcuts, seen)
		local running, reads = false, 0
		local opts = seen.opts({ admission = function()
			if not running then return seen.gates() end
			reads = reads + 1
			return answer(reads, seen)
		end })
		helpers.assert_eq((Shortcuts.consume(star(), opts)), true)
		running, seen.star_reads = true, 0
		body(Shortcuts, seen)
	end)
end

helpers.describe("keyboard ★ slot: gates that stop answering during the run", function()
	helpers.it("keyboard-withdrawn: unreadable gates do not even read the ★ source", function()
		star_run(function() return nil end, function(_, seen)
			seen.queue[1]()
			helpers.assert_eq(seen.star_reads, 0)
			helpers.assert_eq(seen.fired, {})
		end)
	end)

	helpers.it("keyboard-withdrawn: a second read that answers nothing runs nothing and does not raise", function()
		star_run(function(read, seen) if read ~= 2 then return seen.gates() end end, function(_, seen)
			local ran, err = pcall(seen.queue[1])
			helpers.assert_eq(ran, true, tostring(err))
			helpers.assert_eq(seen.fired, {})
		end)
	end)
end)

--- Claims a chord, then lets the pause reader take the configuration at its read `at`.
--- @return number reads_at_log Pause reads made when the run was logged; nil when it was not.
--- @return table fired Actions run.
local function run_overtaken_at(at)
	local reads_at_log, fired
	with_module({ primary_a = "select_line" }, function(Shortcuts, seen)
		local reads, running = 0, false
		local opts = seen.opts({ pause_epoch = function()
			if running then
				reads = reads + 1
				if reads == at then change_hands(Shortcuts) end
			end
			return 1
		end })
		helpers.assert_eq((Shortcuts.consume(chord(), opts)), true)
		running = true
		local Logger = require("core.logger.engine.shim")
		local debug_line = Logger.debug
		Logger.debug = function(tag, format, ...)
			if format:find("fired", 1, true) then reads_at_log = reads end
			return debug_line(tag, format, ...)
		end
		local ok, err = pcall(seen.queue[1])
		Logger.debug = debug_line
		helpers.assert_true(ok, tostring(err))
		fired = seen.fired
	end)
	return reads_at_log, fired
end

helpers.describe("keyboard delivery: overtaken before it is logged", function()
	helpers.it("keyboard-withdrawn: a chord whose pause reader takes the configuration is not logged as run", function()
		local total = assert(run_overtaken_at(0), "a clean run is logged")
		helpers.assert_true(total >= 1, tostring(total))
		for at = 1, total do
			local reads_at_log, fired = run_overtaken_at(at)
			helpers.assert_eq(reads_at_log, nil, "pause read " .. at)
			helpers.assert_eq(fired, {}, "pause read " .. at)
		end
	end)
end)
