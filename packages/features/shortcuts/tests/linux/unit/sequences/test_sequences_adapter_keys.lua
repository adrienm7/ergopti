--- tests/unit/shortcuts/sequences/test_sequences_adapter_keys.lua

--- ==============================================================================
--- MODULE: Which keys the Linux sequences read
--- DESCRIPTION:
--- Every modifier key of an evdev keyboard is one half of a release pair and,
--- for all but AltGr, a lone tap of its role; what the adapter cannot name it
--- leaves alone; a configuration it cannot read is refused with its reason;
--- and a pause, a tap-hold or a stopped adapter each leave the keys alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codes = require("platform.input.evdev_codes")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()
local config_path = nil

local function restore()
	local Sequences = package.loaded["shortcuts.engine.sequences"]
	if Sequences then Sequences.stop() end
	package.loaded["shortcuts.engine.sequences"] = nil
	put_back()
	if config_path then os.remove(config_path) config_path = nil end
end

--- A recording world over a config.toml body; nothing is started.
--- @param body string The config.toml text.
--- @param world table|nil { window, initialized, loaded_hold, claims = { key_id = true } }.
--- @return table Sequences, table seen, table ports
local function prepare(body, world)
	restore()
	world = world or {}
	local seen = { executed = {}, pressed = {}, queue = {}, delays = {}, logs = {}, now = 1000,
		active = true, active_asks = 0 }
	config_path = World.config_file(body)
	replace("settings.engine.paths", { config = function() return config_path end })
	replace("core.i18n.engine.i18n", { get = function(name) return name end })
	replace("core.logger.engine.monotonic", { now_ms = function() return seen.now end })
	local logger = setmetatable({}, { __index = function(_, level)
		return function(tag, message, ...)
			seen.logs[#seen.logs + 1] = { level = level, tag = tag, text = string.format(message, ...) }
		end
	end })
	replace("core.logger.engine.shim", logger)
	replace("shortcuts.engine.keyboard_shortcuts", {
		get_assignments = function() return {} end,
		collision_identity = function(key) if key ~= "?" then return key:lower() end end,
	})
	replace("shortcuts.engine.caps_word_auto_off", { tell_action = function() end, tell_chord = function() end })
	replace("tap_hold.engine.manager", {
		is_initialized = function() return world.initialized ~= false end,
		is_active = function() return world.claims ~= nil and world.running ~= false end,
		lone_tap_max_ms = function() return world.window or 500 end,
		claims_tap = function(id) return (world.claims or {})[id] == true end,
		set_release_pairs = function(list, shortcuts_on) seen.release_pairs, seen.pairs_live = list, shortcuts_on() end,
	})
	local Sequences = require("shortcuts.engine.sequences")
	local ports = {
		defer = function(fn, delay)
			seen.delays[#seen.delays + 1] = delay
			seen.queue[#seen.queue + 1] = { at = seen.now + delay, fn = fn }
			return true
		end,
		execute = function(action) seen.executed[#seen.executed + 1] = action end,
		press = function(combo) seen.pressed[#seen.pressed + 1] = combo end,
		notify = function() end,
		app = function() return nil end,
		active = function() seen.active_asks = seen.active_asks + 1 return seen.active end,
		enabled = function() return true end,
		action_label = function(action) return action end,
	}
	function seen.advance(to) World.advance(seen, to) end
	return Sequences, seen, ports
end

--- The same world, started.
local function fixture(body, world)
	local Sequences, seen, ports = prepare(body, world)
	Sequences.start(ports)
	return Sequences, seen
end

--- One key going down then up, `held` milliseconds apart.
local function tap(Sequences, seen, code, at, held)
	seen.advance(at)
	Sequences.on_physical(code, 1)
	seen.advance(at + (held or 40))
	Sequences.on_physical(code, 0)
end

--- Taps a modifier twice and answers the actions that ran.
local function double(Sequences, seen, code, held, gap)
	gap = gap or 100
	tap(Sequences, seen, code, seen.now + 2000, held)
	tap(Sequences, seen, code, seen.now + gap, held)
	seen.advance(seen.now + 1000)
	local ran = table.concat(seen.executed, ",")
	seen.executed = {}
	return ran
end

local function key(char, mods, code) return { key = char, code = code or 30, mods = mods or {} } end

helpers.describe("Linux sequences: every modifier key", function()
	helpers.it("(mutation-sequences) each key taps the role of its kind, whichever side it is on", function()
		for role, codes in pairs({
			shift = { Codes.KEY_LEFTSHIFT, Codes.KEY_RIGHTSHIFT },
			primary = { Codes.KEY_LEFTCTRL, Codes.KEY_RIGHTCTRL },
			alt = { Codes.KEY_LEFTALT },
			meta = { Codes.KEY_LEFTMETA, Codes.KEY_RIGHTMETA },
		}) do
			for _, code in ipairs(codes) do
				-- The tap-holds run and claim nothing: the key without a tap-hold id included.
				local Sequences, seen = fixture(
					'[shortcuts.sequences]\n"double-' .. role .. '" = "select_line"\n', { claims = {} })
				helpers.assert_eq(double(Sequences, seen, code), "select_line", role .. " from " .. code)
				restore()
			end
		end
	end)

	helpers.it("(mutation-sequences) the editor lists every lone-tap key in code order, with its tap-hold id", function()
		local Sequences = fixture("")
		helpers.assert_eq(Sequences.modifiers(), {
			{ role = "primary", key = "left_ctrl" }, { role = "shift", key = "left_shift" },
			{ role = "shift", key = "right_shift" }, { role = "alt", key = "left_alt" },
			{ role = "primary", key = "right_ctrl" }, { role = "meta", key = "win" }, { role = "meta" },
		})
		restore()
	end)

	helpers.it("(mutation-sequences) each releasable key is one half of its release pair", function()
		for _, pair in ipairs({
			{ "left_shift-right_shift", Codes.KEY_LEFTSHIFT, Codes.KEY_RIGHTSHIFT },
			{ "left_ctrl-right_shift", Codes.KEY_LEFTCTRL, Codes.KEY_RIGHTSHIFT },
		}) do
			local Sequences, seen = fixture('[shortcuts.sequences]\n"release-' .. pair[1] .. '" = "select_line"\n')
			Sequences.on_physical(pair[2], 1)
			Sequences.on_physical(pair[3], 1)
			Sequences.on_physical(pair[2], 0)
			Sequences.on_physical(pair[3], 0)
			seen.advance(2000)
			helpers.assert_eq(seen.executed, { "select_line" }, pair[1])
			restore()
		end
	end)

	helpers.it("(mutation-sequences) the bound pairs are answered while running, none otherwise", function()
		local Sequences = prepare("")
		helpers.assert_eq(Sequences.release_pairs(), {}, "not started")
		restore()
		local Running, seen = fixture("")
		helpers.assert_eq(Running.release_pairs(), { { "left_ctrl", "left_shift" } })
		helpers.assert_eq(Running._session():release_pairs(), Running.release_pairs())
		helpers.assert_eq(seen.pairs_live, true)
		Running.stop()
		helpers.assert_eq(seen.release_pairs, {})
		helpers.assert_eq(seen.pairs_live, false, "stopped, no pair is live whatever the switch says")
		restore()
	end)
end)

helpers.describe("Linux sequences: how long and when a tap is alone", function()
	--- Holds Shift alone `held` ms then types S; answers what ran.
	local function held_then_s(world, held)
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-shift-s" = "select_line"\n', world)
		tap(Sequences, seen, Codes.KEY_LEFTSHIFT, 1000, held)
		Sequences.on_key(key("s"))
		seen.advance(5000)
		restore()
		return seen.executed[1] or ""
	end

	helpers.it("(mutation-sequences) the tap-hold's lone-tap time bounds a modifier tap", function()
		helpers.assert_eq(held_then_s({ window = 500 }, 400), "select_line", "400 ms under 500")
		helpers.assert_eq(held_then_s({ window = 1 }, 60), "", "1 ms is a real bound")
	end)

	helpers.it("(mutation-sequences) a strict or absent tap-hold leaves the hold delay", function()
		for _, world in ipairs({ { window = 0 }, { initialized = false } }) do
			helpers.assert_eq(held_then_s(world, 60), "select_line")
			helpers.assert_eq(held_then_s(world, 300), "", "held past the delay")
		end
	end)

	helpers.it("(mutation-sequences) only a running, initialized tap-hold claims a key's tap", function()
		local claims = { left_shift = true }
		local rows = {
			{ { claims = claims }, "" },
			{ { claims = claims, running = false }, "select_line" },
			{ { claims = claims, initialized = false }, "select_line" },
		}
		for index, row in ipairs(rows) do
			local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n', row[1])
			helpers.assert_eq(double(Sequences, seen, Codes.KEY_LEFTSHIFT), row[2], "row " .. index)
			restore()
		end
	end)
end)

helpers.describe("Linux sequences: what ends a modifier tap", function()
	helpers.it("(mutation-sequences) letting go of a letter under Shift does not end the tap", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n')
		for _, at in ipairs({ 1000, 1100 }) do
			seen.advance(at)
			Sequences.on_physical(Codes.KEY_LEFTSHIFT, 1)
			Sequences.on_physical(31, 0)
			Sequences.on_physical(Codes.KEY_LEFTSHIFT, 0)
		end
		seen.advance(2000)
		helpers.assert_eq(seen.executed, { "select_line" })
		restore()
	end)

	helpers.it("(mutation-sequences) a repeat of a modifier is no release", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-shift-s" = "select_line"\n')
		seen.advance(1000)
		Sequences.on_physical(Codes.KEY_LEFTSHIFT, 1)
		seen.advance(1050)
		Sequences.on_physical(Codes.KEY_LEFTSHIFT, 2)
		-- The real release comes far past the lone-tap time.
		seen.advance(1900)
		Sequences.on_physical(Codes.KEY_LEFTSHIFT, 0)
		Sequences.on_key(key("s"))
		seen.advance(3000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(mutation-sequences) a key the hook hands over under Shift ends the tap, bound or not", function()
		for _, char in ipairs({ "x", "k" }) do
			local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n'
				.. '"seq-primary_k-s" = "select_line"\n')
			seen.advance(1000)
			Sequences.on_physical(Codes.KEY_LEFTSHIFT, 1)
			Sequences.on_key(key(char))
			Sequences.on_physical(Codes.KEY_LEFTSHIFT, 0)
			tap(Sequences, seen, Codes.KEY_LEFTSHIFT, 1100)
			seen.advance(2000)
			helpers.assert_eq(seen.executed, {}, char)
			restore()
		end
	end)

	helpers.it("(mutation-sequences) paused, two bound keys let go together run nothing", function()
		local Sequences, seen = fixture("")
		seen.active = false
		Sequences.on_physical(Codes.KEY_LEFTSHIFT, 1)
		Sequences.on_physical(Codes.KEY_LEFTCTRL, 1)
		Sequences.on_physical(Codes.KEY_LEFTSHIFT, 0)
		Sequences.on_physical(Codes.KEY_LEFTCTRL, 0)
		seen.advance(2000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)
end)

helpers.describe("Linux sequences: taps around a pause", function()
	-- The release of a paused tap was dropped, so the adapter kept the key as
	-- held and ignored the first tap after the resume.
	helpers.it("(paused-modifier-tap) the first tap after a paused one counts", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n')
		seen.active = false
		tap(Sequences, seen, Codes.KEY_LEFTSHIFT, 1000)
		seen.active = true
		helpers.assert_eq(double(Sequences, seen, Codes.KEY_LEFTSHIFT), "select_line")
		restore()
	end)

	helpers.it("(paused-modifier-tap) a tap begun while paused is none, even let go after the resume", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-shift-s" = "select_line"\n')
		seen.active = false
		seen.advance(1000)
		Sequences.on_physical(Codes.KEY_LEFTSHIFT, 1)
		seen.active = true
		seen.advance(1040)
		Sequences.on_physical(Codes.KEY_LEFTSHIFT, 0)
		Sequences.on_key(key("s"))
		seen.advance(3000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(paused-modifier-tap) a release pair begun while paused runs nothing", function()
		local Sequences, seen = fixture("")
		seen.active = false
		seen.advance(1000)
		Sequences.on_physical(Codes.KEY_LEFTSHIFT, 1)
		seen.active = true
		Sequences.on_physical(Codes.KEY_LEFTCTRL, 1)
		seen.advance(1040)
		Sequences.on_physical(Codes.KEY_LEFTSHIFT, 0)
		Sequences.on_physical(Codes.KEY_LEFTCTRL, 0)
		seen.advance(3000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(mutation-sequences) before start() and once stopped the keys are left alone", function()
		local Sequences = prepare("")
		helpers.assert_true(pcall(Sequences.on_physical, Codes.KEY_LEFTSHIFT, 1))
		Sequences.on_pointer()
		helpers.assert_eq(Sequences.on_key(key("k", { ctrl = true })), false)
		restore()
	end)
end)

helpers.describe("Linux sequences: what a press is", function()
	helpers.it("(mutation-sequences) names Alt chords, and answers nothing for what it cannot name", function()
		local Sequences = fixture("")
		helpers.assert_eq(Sequences.step_of(key("c", { alt = true })), "alt_c")
		helpers.assert_eq({ Sequences.step_of(key("c", { alt = true, ctrl = true }, 46)) },
			{ require("shortcuts.engine.slot_roles").from_native("linux", { "ctrl", "alt" }, "c"), "c" })
		helpers.assert_eq({ Sequences.step_of(key("", {}, Codes.KEY_ESC)) }, { "escape", "escape" })
		helpers.assert_eq(Sequences.step_of(nil), nil)
		helpers.assert_eq(Sequences.step_of(key("?", { ctrl = true })), nil)
		helpers.assert_eq(Sequences.combo_of("alt_c"), "alt+c")
		helpers.assert_eq(Sequences.combo_of("escape"), nil, "a bare key has no chord to replay")
		restore()
	end)

	helpers.it("(mutation-sequences) a chord no slot can name goes through a waiting sequence", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		Sequences.on_key(key("k", { ctrl = true }))
		helpers.assert_eq(Sequences.on_key(key("_", { ctrl = true })), false)
		helpers.assert_eq(Sequences.on_key(key("s")), true, "the sequence still waits")
		seen.advance(1001)
		helpers.assert_eq(seen.executed, { "select_line" })
		restore()
	end)

	helpers.it("(mutation-sequences) an unbound key asks the daemon nothing and is never claimed", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		helpers.assert_eq(Sequences.on_key(key("x")), false)
		helpers.assert_eq(Sequences.on_key(key("?", { ctrl = true })), false)
		helpers.assert_eq(seen.active_asks, 0)
		restore()
	end)

	helpers.it("(mutation-sequences) a pause drops the waiting sequence", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		helpers.assert_eq(Sequences.on_key(key("k", { ctrl = true })), true)
		seen.active = false
		helpers.assert_eq(Sequences.on_key(key("s")), false)
		seen.active = true
		helpers.assert_eq(Sequences.on_key(key("s")), false, "the sequence did not survive the pause")
		seen.advance(1001)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(mutation-sequences) Escape ends a waiting sequence", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		Sequences.on_key(key("k", { ctrl = true }))
		Sequences.on_key(key("", {}, Codes.KEY_ESC))
		helpers.assert_eq(Sequences.on_key(key("s")), false)
		seen.advance(1001)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)
end)

helpers.describe("Linux sequences: running and logging", function()
	helpers.it("(mutation-sequences) the action runs on the very next tick", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		Sequences.on_key(key("k", { ctrl = true }))
		seen.delays = {}
		Sequences.on_key(key("s"))
		helpers.assert_eq(seen.delays[1], 0)
		restore()
	end)

	helpers.it("(mutation-sequences) a swallowed bare key that has no chord is reported, not pressed", function()
		local Sequences, seen = fixture(
			'[shortcuts.sequences]\n"double-shift" = { action = "select_line", swallow = true }\n')
		tap(Sequences, seen, Codes.KEY_LEFTSHIFT, 1000)
		seen.advance(3000)
		helpers.assert_eq(seen.pressed, {})
		local errors = {}
		for _, line in ipairs(seen.logs) do if line.level == "error" then errors[#errors + 1] = line.text end end
		helpers.assert_eq(errors, { "Cannot replay shift: no uinput combo for it." })
		restore()
	end)

	helpers.it("(mutation-sequences) its log lines carry the sequences' tag", function()
		local _, seen = fixture("")
		helpers.assert_true(#seen.logs > 0)
		for _, line in ipairs(seen.logs) do helpers.assert_eq(line.tag, "shortcuts.engine.sequences", line.text) end
		restore()
	end)
end)

helpers.describe("Linux sequences: reading config.toml", function()
	--- What read_config() raises over one configuration path.
	local function refusal(path)
		local Sequences = prepare("")
		package.loaded["settings.engine.paths"] = { config = function() return path end }
		local ok, detail = pcall(Sequences.read_config)
		restore()
		helpers.assert_eq(ok, false)
		return tostring(detail)
	end

	helpers.it("(mutation-sequences) an absent file is an empty configuration", function()
		local Sequences = prepare("")
		os.remove(config_path)
		helpers.assert_eq(Sequences.read_config(), {})
		restore()
	end)

	helpers.it("(mutation-sequences) an unreadable or malformed one is refused with its reason", function()
		local unreadable = refusal((os.getenv("TMPDIR") or "/tmp"))
		helpers.assert_eq(unreadable:find("shortcut sequences: cannot read configuration: ", 1, true), 1, unreadable)
		local broken = World.config_file("[shortcuts\n")
		local malformed = refusal(broken)
		os.remove(broken)
		helpers.assert_eq(malformed:find("shortcut sequences: malformed configuration: ", 1, true), 1, malformed)
	end)
end)
