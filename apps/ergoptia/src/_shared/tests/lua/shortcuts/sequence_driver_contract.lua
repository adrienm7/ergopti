--- _shared/tests/lua/shortcuts/sequence_driver_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Driver Composition Contract
--- DESCRIPTION:
--- What the composition shared by macOS and Linux shows and says, which slots
--- and modifier taps it reports taken, and the lifecycle of its owner.
--- ==============================================================================

local DEFAULTS = {
	["shortcuts.sequence_settings.leader"] = "",
	["shortcuts.sequence_settings.unknown_continuation"] = "report",
	["shortcuts.sequence_settings.show_hints"] = true,
}

local TEXTS = {
	["shortcut_sequences.waiting"] = "after {keys}",
	["shortcut_sequences.unknown"] = "nothing on {keys}",
	["shortcut_sequences.hint_line"] = "{key}: {label}",
}

local function translate(key) return TEXTS[key] or ("<" .. key .. ">") end

local KEYBOARD = "shortcuts.engine.keyboard_shortcuts"

--- Runs a case with the keyboard shortcut module replaced, then puts it back.
local function with_keyboard(module, loader, fn)
	local saved, preload = package.loaded[KEYBOARD], package.preload[KEYBOARD]
	package.loaded[KEYBOARD], package.preload[KEYBOARD] = module, loader
	local ok, failure = pcall(fn)
	package.loaded[KEYBOARD], package.preload[KEYBOARD] = saved, preload
	if not ok then error(failure, 0) end
end

--- Everything a session needs, recording what it shows and says.
local function spec(seen)
	seen.timers, seen.shown, seen.notices, seen.hidden = {}, {}, {}, 0
	local function nothing() end
	return {
		driver = "linux",
		decoded = { shortcuts = {
			sequences = { ["seq-leader-v"] = "split", ["seq-leader-t"] = "title" },
			sequence_settings = { leader = "primary_k" },
		} },
		manifest_default = function(key) return DEFAULTS[key] end,
		manifest_rows = function() return {} end,
		modifier_tap_max_ms = 500,
		now = function() return 0 end,
		schedule = function(fn) seen.timers[#seen.timers + 1] = fn end,
		execute = nothing, replay = nothing,
		show_text = function(title, body) seen.shown[#seen.shown + 1] = { title, body } end,
		hide_text = function() seen.hidden = seen.hidden + 1 end,
		notify = function(title, message) seen.notices[#seen.notices + 1] = { title, message } end,
		translate = translate,
		action_label = function(action) return "do " .. action end,
		logger = { warn = nothing, debug = nothing },
		tag = "test",
	}
end

--- The session.
local function session_cases(helpers, Driver, Display)
	helpers.describe("shortcut sequence driver: its session", function()
		helpers.it("(sequence-driver) the which-key list and the unknown notice name the leader's keys", function()
			local seen = {}
			local session = Driver.session(spec(seen))
			local keys = Display.step("linux", "primary_k", translate)
			session:press("primary_k")
			for _, timer in ipairs(seen.timers) do timer() end
			helpers.assert_eq(seen.shown, { { "after " .. keys, "T: do title\nV: do split" } })
			session:press("x")
			helpers.assert_eq(seen.hidden, 1)
			helpers.assert_eq(seen.notices, { { "<menu.shortcuts.sequences>", "nothing on " .. keys .. ", X" } })
		end)

		helpers.it("(sequence-driver) a missing effect is named", function()
			local ok, message = pcall(Driver.session, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(message, "sequence driver: spec required")
			local broken = spec({})
			broken.notify = nil
			ok, message = pcall(Driver.session, broken)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(message, "sequence driver: missing notify")
		end)
	end)
end

--- What is already taken.
local function taken_cases(helpers, Driver)
	helpers.describe("shortcut sequence driver: what is already taken", function()
		helpers.it("(sequence-driver) the assigned keyboard slots, sorted, the unbound ones left out", function()
			local assignments = {}
			for _, key in ipairs({ "z", "m", "a", "q", "c", "x", "b" }) do assignments["primary_" .. key] = "copy" end
			assignments["primary_d"] = "none"
			with_keyboard({ get_assignments = function() return assignments end }, nil, function()
				helpers.assert_eq(Driver.assigned_slots(), { "primary_a", "primary_b", "primary_c", "primary_m",
					"primary_q", "primary_x", "primary_z" })
			end)
		end)

		helpers.it("(sequence-driver) without keyboard shortcuts no slot is taken", function()
			with_keyboard({ get_assignments = function() return nil end }, nil, function()
				helpers.assert_eq(Driver.assigned_slots(), {})
			end)
			with_keyboard(nil, function() error("not on this driver") end, function()
				helpers.assert_eq(Driver.assigned_slots(), {})
			end)
		end)

		helpers.it("(sequence-driver) a role is free while one of its keys is, named once", function()
			local claimed, free = Driver.claimed_modifiers({
				{ role = "shift", key = "left_shift" }, { role = "shift", key = "right_shift" },
				{ role = "shift" }, { role = "primary", key = "left_ctrl" }, { role = "alt" },
			}, function(key) return key == "left_shift" end, function(key) return "tap of " .. key end)
			helpers.assert_eq(claimed, { { role = "shift", key = "left_shift", label = "tap of left_shift" } })
			helpers.assert_eq(free, { "alt", "primary", "shift" })
		end)
	end)
end

--- The owner a driver adapter keeps.
local function owner_world(helpers, Driver)
	local seen = { log = {}, sessions = {} }
	local function record(level) return function(_, fmt, ...) seen.log[#seen.log + 1] = level .. " " .. fmt:format(...) end end
	seen.owner = Driver.owner({
		tag = "test", required = { "active" },
		logger = { start = record("start"), success = record("success"), debug = record("debug"),
			info = record("info") },
		build = function()
			if seen.fail then error("no layout", 0) end
			local session = { stopped = 0, cancelled = 0, options = { bindings = {}, driver = "linux" } }
			function session:first_steps() return { 1, 2 } end
			function session:stop() self.stopped = self.stopped + 1 end
			function session:cancel() self.cancelled = self.cancelled + 1 end
			seen.sessions[#seen.sessions + 1] = session
			return session
		end,
	})
	seen.deps = { active = function() return true end }
	return seen
end

local function owner_cases(helpers, Driver)
	helpers.describe("shortcut sequence driver: its owner", function()
		helpers.it("(sequence-driver) starts, reloads and stops one session, and says so", function()
			local seen = owner_world(helpers, Driver)
			seen.owner.reload()
			seen.owner.stop()
			helpers.assert_eq(#seen.sessions, 0)
			seen.owner.start(seen.deps)
			helpers.assert_eq(seen.owner.session(), seen.sessions[1])
			helpers.assert_eq(seen.owner.deps(), seen.deps)
			seen.owner.reload()
			helpers.assert_eq(seen.sessions[1].stopped, 1)
			helpers.assert_eq(seen.owner.session(), seen.sessions[2])
			seen.owner.stop()
			helpers.assert_eq(seen.sessions[2].stopped, 1)
			helpers.assert_nil(seen.owner.session())
			helpers.assert_eq(seen.log, {
				"start Starting the shortcut sequences…",
				"success Shortcut sequences started (2 first step(s)).",
				"debug Shortcut sequences reloaded (2 first step(s)).",
				"info Shortcut sequences stopped.",
			})
		end)

		helpers.it("(sequence-driver) suspending cancels the wait and hides the session until resumed", function()
			local seen = owner_world(helpers, Driver)
			seen.owner.suspend(true)
			seen.owner.suspend(false)
			seen.owner.start(seen.deps)
			seen.owner.suspend(false)
			helpers.assert_eq(seen.sessions[1].cancelled, 0)
			seen.owner.suspend(true)
			helpers.assert_eq(seen.sessions[1].cancelled, 1)
			helpers.assert_nil(seen.owner.session())
			seen.owner.suspend(false)
			helpers.assert_eq(seen.owner.session(), seen.sessions[1])
			seen.owner.suspend(true)
			seen.owner.stop()
			seen.owner.start(seen.deps)
			helpers.assert_eq(seen.owner.session(), seen.sessions[2], "a new start is not suspended")
		end)

	end)
end

--- What the owner refuses, and what it hands the editor.
local function owner_refusal_cases(helpers, Driver)
	helpers.describe("shortcut sequence driver: its owner's refusals", function()
		helpers.it("(sequence-driver) a start that fails leaves nothing started", function()
			local seen = owner_world(helpers, Driver)
			seen.fail = true
			local ok, message = pcall(seen.owner.start, seen.deps)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(message, "shortcut sequences: no layout")
			helpers.assert_nil(seen.owner.deps())
			seen.fail = false
			seen.owner.start(seen.deps)
			helpers.assert_eq(seen.owner.session(), seen.sessions[1])
		end)

		helpers.it("(sequence-driver) a second start, a missing dependency or a bad owner is refused", function()
			local seen = owner_world(helpers, Driver)
			for _, given in ipairs({ false, {}, { active = true } }) do
				local ok, message = pcall(seen.owner.start, given or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(message, "shortcut sequences: missing dependency active")
			end
			seen.owner.start(seen.deps)
			local ok, message = pcall(function()
				seen.owner.start(seen.deps)
				return true
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(message:match(
				"sequence_driver_contract%.lua:%d+: shortcut sequences: start%(%) called twice$") ~= nil, message)
			local function build() end
			for _, broken in ipairs({ false, { build = build }, { required = {} } }) do
				ok, message = pcall(Driver.owner, broken or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(message, "sequence driver: owner spec required")
			end
		end)

		helpers.it("(sequence-driver) the editor reads the manifest and suspends the running shortcuts", function()
			local function suspend() end
			local manifest = {
				default_for = function() end, declared_section_entries = function() end,
				find_declared_entry_by_path = function(key) return { preset_values = { key } } end,
			}
			local ports = Driver.editor_ports("linux", { suspend = suspend }, manifest,
				function() return { { "alt", "shift" } } end)
			helpers.assert_eq(ports.driver, "linux")
			helpers.assert_true(ports.suspend == suspend)
			helpers.assert_true(ports.manifest_default == manifest.default_for)
			helpers.assert_true(ports.manifest_rows == manifest.declared_section_entries)
			helpers.assert_true(ports.slots == Driver.assigned_slots)
			helpers.assert_eq(ports.presets("a.b"), { "a.b" })
			helpers.assert_eq(ports.layout_switch(), { pairs = { { "alt", "shift" } }, stopped = false })
			helpers.assert_eq(Driver.editor_ports("macos", {}, manifest).layout_switch(),
				{ pairs = {}, stopped = false })
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param modules table { Driver, Display }.
return function(helpers, modules)
	session_cases(helpers, modules.Driver, modules.Display)
	taken_cases(helpers, modules.Driver)
	owner_cases(helpers, modules.Driver)
	owner_refusal_cases(helpers, modules.Driver)
end
