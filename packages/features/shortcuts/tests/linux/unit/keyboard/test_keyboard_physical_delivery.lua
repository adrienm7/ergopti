--- tests/unit/shortcuts/keyboard/test_keyboard_physical_delivery.lua

--- ==============================================================================
--- MODULE: Keyboard Slots, Physical Keys And The ★ Key (Linux)
--- DESCRIPTION:
--- A slot bound to a physical key claims it only with a proven native source and
--- open gates, never against a logical chord of the same press; Super on the key
--- typing ★ runs its slot, the user's own claim on that key winning.
--- ==============================================================================

local helpers = require("tests.helpers")
local logged = require("tests.support.logger_capture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Assignment = require("shortcuts.engine.assignment")

local SLOT = "physical_ctrl_alt_KeyA"
local KNOWN = { none = true, select_line = true, script_reload = true, llm_generate = true,
	open_hotstrings_editor = true }
local CAPTURE = "layouts.adapters.xkb_capture"
local STAR_SOURCE = "shortcuts.engine.star_key_source"

--- Runs a body over a fresh module bound to the rows.
--- @param rows table slot -> action.
--- @param body function Receives (Shortcuts, seen).
local function with_module(rows, body)
	local path = os.tmpname()
	local lines = { "[shortcuts.keyboard]" }
	for slot, action in pairs(rows) do lines[#lines + 1] = string.format("%s = %q", slot, action) end
	Sandbox.write_bytes(path, table.concat(lines, "\n") .. "\n")
	local restore = helpers.keep_loaded({ "shortcuts.engine.keyboard_shortcuts", "settings.engine.paths",
		"gestures.engine.manager", "ai.engine.prediction.engine", CAPTURE, STAR_SOURCE })
	local seen = { fired = {}, queue = {}, epoch = 3, guard = true, gates = { master = true, paused = false,
		inhibited = false }, star_generation = 1,
		rows = { { code = "KeyJ", native_code = 36, identity = "evdev:36", text = "★", native_text = "j",
			direct = true, dead = false } } }
	package.loaded["settings.engine.paths"] = { config = function() return path end }
	package.loaded["ai.engine.prediction.engine"] = nil
	seen.capture = { source_generation = function() return seen.epoch end }
	package.loaded[CAPTURE] = seen.capture
	package.loaded[STAR_SOURCE] = {
		source = function()
			return { generation = seen.star_generation, status = "ready", candidates = seen.rows }
		end,
		known_codes = function() return { KeyJ = true, KeyC = true } end,
	}
	seen.catalogue = {
		is_assignable = function(id) return KNOWN[id] == true end,
		capture_parameter_delivery_guard = function() return function() return seen.guard end end,
		execute_action = function(action, binding) seen.fired[#seen.fired + 1] = action .. "@" .. binding end,
	}
	package.loaded["gestures.engine.manager"] = seen.catalogue
	package.loaded["shortcuts.engine.keyboard_shortcuts"] = nil
	local shipped = Assignment.manifest_defaults
	Assignment.manifest_defaults = function() return {} end
	seen.admission = function()
		return { master = seen.gates.master, paused = seen.gates.paused, inhibited = seen.gates.inhibited }
	end
	seen.opts = function(extra)
		local opts = { admission = seen.admission,
			defer = function(fn) seen.queue[#seen.queue + 1] = fn return true end }
		for key, value in pairs(extra or {}) do opts[key] = value end
		return opts
	end
	local ok, err = pcall(function() body(require("shortcuts.engine.keyboard_shortcuts"), seen) end)
	Assignment.manifest_defaults = shipped
	restore()
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

--- The physical press Ctrl+Alt on the A key, reporting the logical key `key`.
local function physical(key)
	return { physical = true, code = 30, key = key or "a", mods = { ctrl = true, alt = true } }
end

local function claims(Shortcuts, seen, detail, opts)
	local consumed, slot = Shortcuts.consume(detail or physical(), opts or seen.opts())
	return { consumed, slot }
end

helpers.describe("keyboard physical slots", function()
	helpers.it("keyboard-physical: a proven press is claimed and run once", function()
		with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
			helpers.assert_eq(claims(Shortcuts, seen), { true, SLOT })
			seen.queue[1]()
			helpers.assert_eq(seen.fired, { "select_line@keyboard__" .. SLOT })
		end)
	end)

	helpers.it("keyboard-physical: generation zero is a proven source", function()
		with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
			seen.epoch = 0
			helpers.assert_eq(claims(Shortcuts, seen), { true, SLOT })
			seen.queue[1]()
			helpers.assert_eq(#seen.fired, 1)
		end)
	end)

	helpers.it("keyboard-physical: nothing is claimed without its proofs", function()
		local refusals = {
			["negative source"] = function(seen) seen.epoch = -1 end,
			["fractional source"] = function(seen) seen.epoch = 1.5 end,
			["textual source"] = function(seen) seen.epoch = "3" end,
			["failing source"] = function(seen) seen.capture.source_generation = function() error("gone") end end,
			["no parameter guard"] = function(seen) seen.catalogue.capture_parameter_delivery_guard = nil end,
			["a stale parameter"] = function(seen) seen.guard = false end,
			["a failing parameter"] = function(seen)
				seen.catalogue.capture_parameter_delivery_guard = function() return function() error("x") end end
			end,
			paused = function(seen) seen.gates.paused = true end,
			["master off"] = function(seen) seen.gates.master = false end,
			inhibited = function(seen) seen.gates.inhibited = true end,
		}
		for name, refuse in pairs(refusals) do
			with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
				refuse(seen)
				helpers.assert_eq(claims(Shortcuts, seen), { false }, name)
				helpers.assert_eq(#seen.queue, 0, name)
			end)
		end
		with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
			local opts = seen.opts()
			opts.admission = nil
			helpers.assert_eq(claims(Shortcuts, seen, nil, opts), { false }, "no admission")
			opts.admission = function() return "open" end
			helpers.assert_eq(claims(Shortcuts, seen, nil, opts), { false }, "unreadable admission")
			opts.admission = function() error("gone") end
			helpers.assert_eq(claims(Shortcuts, seen, nil, opts), { false }, "failing admission")
			helpers.assert_eq(claims(Shortcuts, seen, nil, seen.opts({ only_script = true })), { false })
			Shortcuts.physical_delivery_available = function() return false end
			helpers.assert_eq(claims(Shortcuts, seen), { false }, "no native delivery")
			helpers.assert_eq(#seen.queue, 0)
		end)
	end)

	helpers.it("keyboard-physical: an unbound or injected key stays the application's", function()
		with_module({ primary_q = "select_line" }, function(Shortcuts, seen)
			helpers.assert_eq(claims(Shortcuts, seen), { false })
		end)
		with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
			local injected = physical()
			injected.physical = nil
			helpers.assert_eq(claims(Shortcuts, seen, injected), { false })
		end)
	end)
end)

helpers.describe("keyboard physical slots: who keeps the key", function()
	helpers.it("keyboard-physical: a chosen None reserves the key for the application", function()
		with_module({ [SLOT] = "none" }, function(Shortcuts, seen)
			helpers.assert_eq(claims(Shortcuts, seen), { false, SLOT })
			helpers.assert_eq(#seen.queue, 0)
		end)
	end)

	helpers.it("keyboard-physical: an AI action is unarmed while the AI is off", function()
		with_module({ [SLOT] = "llm_generate" }, function(Shortcuts, seen)
			helpers.assert_eq(claims(Shortcuts, seen), { false })
		end)
	end)

	helpers.it("keyboard-physical: a logical chord of the same press goes first", function()
		local rows = { [SLOT] = "select_line", primary_a = "script_reload", alt_a = "script_reload",
			primary_shift_a = "script_reload", meta_a = "script_reload", meta_star = "script_reload" }
		with_module(rows, function(Shortcuts, seen)
			helpers.assert_eq(claims(Shortcuts, seen), { true, SLOT }, "none of these needs Ctrl+Alt")
		end)
		for _, logical in ipairs({ { "primary_a", { ctrl = true } }, { "alt_a", { alt = true } },
			{ "primary_shift_a", { ctrl = true, shift = true } }, { "meta_a", { meta = true } } }) do
			local slot = "physical_" .. table.concat((function()
				local names = {}
				for _, name in ipairs({ "ctrl", "alt", "shift", "meta" }) do
					if logical[2][name] then names[#names + 1] = name == "meta" and "super" or name end
				end
				return names
			end)(), "_") .. "_KeyA"
			with_module({ [logical[1]] = "script_reload", [slot] = "select_line" }, function(Shortcuts, seen)
				local detail = { physical = true, code = 30, key = "a", mods = logical[2] }
				helpers.assert_eq(claims(Shortcuts, seen, detail), { true, logical[1] }, logical[1])
				seen.queue[1]()
				helpers.assert_eq(seen.fired, { "script_reload@keyboard__" .. logical[1] })
			end)
			with_module({ [logical[1]] = "none", [slot] = "select_line" }, function(Shortcuts, seen)
				local detail = { physical = true, code = 30, key = "a", mods = logical[2] }
				helpers.assert_eq(claims(Shortcuts, seen, detail), { false, logical[1] }, logical[1] .. " None")
			end)
		end
	end)

	helpers.it("keyboard-physical: what changes before the run withdraws it", function()
		local changes = {
			["source switched"] = function(_, seen) seen.epoch = 4 end,
			["source lost"] = function(_, seen) seen.epoch = -1 end,
			paused = function(_, seen) seen.gates.paused = true end,
			master = function(_, seen) seen.gates.master = false end,
			inhibited = function(_, seen) seen.gates.inhibited = true end,
			parameters = function(_, seen) seen.guard = false end,
			delivery = function(Shortcuts) Shortcuts.physical_delivery_available = function() return false end end,
			rebound = function(Shortcuts) Shortcuts.set_action(SLOT, "script_reload") end,
			owner = function(Shortcuts)
				local owner = {}
				Shortcuts.acquire_configuration(owner)
				Shortcuts.release_configuration(owner)
			end,
		}
		for name, change in pairs(changes) do
			with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
				helpers.assert_eq(claims(Shortcuts, seen), { true, SLOT }, name)
				change(Shortcuts, seen)
				seen.queue[1]()
				helpers.assert_eq(seen.fired, {}, name)
			end)
		end
	end)
end)

--- Super on the key typing ★.
local function star(extra)
	local detail = { physical = true, code = 36, key = "j", mods = { meta = true } }
	for key, value in pairs(extra or {}) do detail[key] = value end
	return detail
end

helpers.describe("keyboard ★ slot", function()
	helpers.it("keyboard-star: Super on the key typing ★ runs its action", function()
		with_module({}, function(Shortcuts, seen)
			helpers.assert_eq(claims(Shortcuts, seen, star()), { true, "meta_star" })
			seen.queue[1]()
			helpers.assert_eq(seen.fired, { "open_hotstrings_editor@keyboard__meta_star" })
		end)
	end)

	helpers.it("keyboard-star: another key, another modifier or no admission is not the slot", function()
		with_module({}, function(Shortcuts, seen)
			local refused = {
				injected = star({ physical = false }), ["another key"] = star({ code = 37 }),
				["no Super"] = star({ mods = {} }),
				["no modifier table"] = { physical = true, code = 36, key = "j" },
			}
			for _, name in ipairs({ "ctrl", "shift", "alt", "altgr" }) do
				refused[name] = star({ mods = { meta = true, [name] = true } })
			end
			for name, detail in pairs(refused) do
				helpers.assert_eq(claims(Shortcuts, seen, detail), { false }, name)
			end
			local opts = seen.opts()
			opts.admission = nil
			helpers.assert_eq(claims(Shortcuts, seen, star(), opts), { false }, "no admission")
			seen.gates.paused = true
			helpers.assert_eq(claims(Shortcuts, seen, star()), { false }, "paused")
			helpers.assert_eq(#seen.queue, 0)
		end)
	end)

	helpers.it("keyboard-star: the user's own claim on that key wins over the slot", function()
		for _, slot in ipairs({ "meta_j", "physical_super_KeyJ" }) do
			with_module({ [slot] = "select_line" }, function(Shortcuts, seen)
				local decision = Shortcuts.star_slot_decision(seen.admission())
				helpers.assert_eq(decision.active, false, slot)
				helpers.assert_eq(decision.reason, "explicit_assignment", slot)
			end)
		end
		with_module({ meta_q = "select_line" }, function(Shortcuts, seen)
			helpers.assert_eq(Shortcuts.star_slot_decision(seen.admission()).active, true)
		end)
		with_module({ meta_j = "select_line" }, function(Shortcuts, seen)
			seen.rows[1].dead = true
			helpers.assert_eq(Shortcuts.star_slot_decision(seen.admission()).reason, "source_dead")
		end)
		with_module({ meta_j = "select_line" }, function(Shortcuts, seen)
			seen.rows[1].native_text = nil
			seen.rows[1].text = "★"
			helpers.assert_eq(Shortcuts.star_slot_decision(seen.admission()).active, true,
				"a key named by ★ alone carries no logical slot")
		end)
	end)
end)

helpers.describe("keyboard ★ slot: a queued run", function()
	helpers.it("keyboard-star: what changes before the run withdraws the slot", function()
		local changes = {
			["source moved"] = function(_, seen) seen.star_generation = 2 end,
			["key lost"] = function(_, seen) seen.rows = {} end,
			paused = function(_, seen) seen.gates.paused = true end,
			master = function(_, seen) seen.gates.master = false end,
			inhibited = function(_, seen) seen.gates.inhibited = true end,
			["another reader"] = function(_, seen, opts) opts.admission = function() return seen.admission() end end,
			["another policy"] = function(Shortcuts)
				local real = Shortcuts.star_slot_decision
				Shortcuts.star_slot_decision = function(...) return real(...) end
			end,
			["failing policy"] = function(_, seen)
				package.loaded[STAR_SOURCE].source = function() error("gone") end
			end,
			["unreadable gates"] = function(_, seen) seen.gates = setmetatable({}, { __index = error }) end,
			rebound = function(Shortcuts) Shortcuts.set_action("meta_star", "select_line") end,
		}
		for name, change in pairs(changes) do
			with_module({}, function(Shortcuts, seen)
				local opts = seen.opts()
				helpers.assert_eq((Shortcuts.consume(star(), opts)), true, name)
				change(Shortcuts, seen, opts)
				seen.queue[1]()
				helpers.assert_eq(seen.fired, {}, name)
			end)
		end
	end)
end)

local function ran(lines)
	for _, line in ipairs(lines) do
		if line:find("Keyboard shortcut fired", 1, true) then return true end
	end
	return false
end

--- The three kinds of claimed chord: its rows and the press that claims it.
local KINDS = {
	logical = { rows = { primary_a = "select_line" },
		press = { physical = true, code = 30, key = "a", mods = { ctrl = true } } },
	physical = { rows = { [SLOT] = "select_line" }, press = physical() },
	star = { rows = {}, press = { physical = true, code = 36, key = "j", mods = { meta = true } } },
}

--- Claims one kind, then runs it while `during(seen, shortcuts, read)` acts at
--- each read of the live gates; its answer replaces that read's.
local function deliver(kind, during, body)
	with_module(KINDS[kind].rows, function(Shortcuts, seen)
		local reads, running = 0, false
		local opts = seen.opts({ admission = function()
			if not running then return seen.admission() end
			reads = reads + 1
			local answer = during and during(seen, Shortcuts, reads)
			if answer ~= nil then return answer end
			return seen.admission()
		end })
		helpers.assert_eq((Shortcuts.consume(KINDS[kind].press, opts)), true, kind)
		running = true
		local lines = logged(seen.queue[1])
		body(seen, reads, lines)
	end)
end

local WITHDRAWALS = {
	["gates raise"] = function() error("gates gone") end,
	["gates answer no table"] = function() return "open" end,
	["gates close"] = function(seen) seen.gates.paused = true end,
	["the configuration changes hands"] = function(_, Shortcuts) local owner = {}
		Shortcuts.acquire_configuration(owner)
		Shortcuts.release_configuration(owner)
	end,
}

helpers.describe("keyboard delivery: every read of the gates can withdraw it", function()
	helpers.it("keyboard-sweep: a refusal at any read of a delivery runs nothing", function()
		for kind in pairs(KINDS) do
			local total
			deliver(kind, nil, function(seen, reads) total = reads helpers.assert_eq(#seen.fired, 1, kind) end)
			helpers.assert_true(total >= 1, kind .. " reads its gates while delivering")
			for name, withdraw in pairs(WITHDRAWALS) do
				for at = 1, total do
					deliver(kind, function(seen, Shortcuts, read)
						if read == at then return withdraw(seen, Shortcuts) end
					end, function(seen, _, lines)
						helpers.assert_eq(seen.fired, {}, kind .. ", " .. name .. " at read " .. at)
						helpers.assert_eq(at == 1 and ran(lines), false, kind .. ", " .. name .. ": not logged as run")
					end)
				end
			end
		end
	end)
end)

helpers.describe("keyboard delivery: a chord withdrawn before it is logged", function()
	helpers.it("keyboard-sweep: a chord already withdrawn is not logged as run", function()
		local changes = {
			logical = function(seen) seen.gates.paused = true end,
			physical = function(seen) seen.gates.paused = true end,
			star = function(seen) seen.rows = {} end,
		}
		for kind, change in pairs(changes) do
			with_module(KINDS[kind].rows, function(Shortcuts, seen)
				helpers.assert_eq((Shortcuts.consume(KINDS[kind].press, seen.opts())), true, kind)
				change(seen)
				helpers.assert_eq(ran(logged(seen.queue[1])), false, kind)
			end)
		end
	end)

	helpers.it("keyboard-sweep: a change made while it is logged still withdraws it", function()
		local changes = {
			logical = function(seen) seen.gates.paused = true end,
			physical = function(seen) seen.guard = false end,
			star = function(seen) seen.rows = {} end,
		}
		for kind, change in pairs(changes) do
			with_module(KINDS[kind].rows, function(Shortcuts, seen)
				local Logger = require("core.logger.engine.shim")
				helpers.assert_eq((Shortcuts.consume(KINDS[kind].press, seen.opts())), true, kind)
				local debug_line, logs = Logger.debug, 0
				Logger.debug = function(tag, format, ...)
					if format:find("fired", 1, true) then logs = logs + 1 change(seen) end
				end
				local ok, err = pcall(seen.queue[1])
				Logger.debug = debug_line
				helpers.assert_true(ok, tostring(err))
				helpers.assert_eq(logs, 1, kind)
				helpers.assert_eq(seen.fired, {}, kind)
			end)
		end
	end)
end)

helpers.describe("keyboard delivery: a replaced ★ policy", function()
	helpers.it("keyboard-sweep: the gates are not asked for it", function()
		with_module({}, function(Shortcuts, seen)
			local asked = 0
			local opts = seen.opts({ admission = function() asked = asked + 1 return seen.admission() end })
			helpers.assert_eq((Shortcuts.consume(KINDS.star.press, opts)), true)
			local real = Shortcuts.star_slot_decision
			Shortcuts.star_slot_decision = function(...) return real(...) end
			local before = asked
			seen.queue[1]()
			helpers.assert_eq(asked, before)
			helpers.assert_eq(seen.fired, {})
		end)
	end)
end)

helpers.describe("keyboard physical slots: who keeps the key, again", function()
	helpers.it("keyboard-physical: a None reservation holds without delivery or parameter guard", function()
		with_module({ [SLOT] = "none" }, function(Shortcuts, seen)
			Shortcuts.physical_delivery_available = function() return false end
			helpers.assert_eq(claims(Shortcuts, seen), { false, SLOT })
		end)
		with_module({ [SLOT] = "none" }, function(Shortcuts, seen)
			seen.catalogue.capture_parameter_delivery_guard = nil
			helpers.assert_eq(claims(Shortcuts, seen), { false, SLOT })
		end)
	end)

	helpers.it("keyboard-physical: a chord lacking Shift or Super leaves the physical slot its press", function()
		for extra, slot in pairs({ shift = "physical_ctrl_shift_KeyA", meta = "physical_ctrl_super_KeyA" }) do
			with_module({ primary_a = "script_reload", [slot] = "select_line" }, function(Shortcuts, seen)
				local press = { physical = true, code = 30, key = "a", mods = { ctrl = true, [extra] = true } }
				helpers.assert_eq(claims(Shortcuts, seen, press), { true, slot }, extra)
			end)
		end
	end)

	helpers.it("keyboard-physical: the gates are not asked once the capture changed hands", function()
		with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
			seen.catalogue.capture_parameter_delivery_guard = function()
				local owner = {}
				Shortcuts.acquire_configuration(owner)
				Shortcuts.release_configuration(owner)
				return function() return true end
			end
			local asked = 0
			local opts = seen.opts({ admission = function() asked = asked + 1 return seen.admission() end })
			helpers.assert_eq(claims(Shortcuts, seen, nil, opts), { false })
			helpers.assert_eq(asked, 0)
		end)
	end)

	helpers.it("keyboard-physical: a parameter read that takes the configuration claims nothing", function()
		for at = 1, 30 do
			with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
				local reads = 0
				seen.catalogue.capture_parameter_delivery_guard = function()
					return function()
						reads = reads + 1
						if reads == at then
							local owner = {}
							Shortcuts.acquire_configuration(owner)
							Shortcuts.release_configuration(owner)
						end
						return true
					end
				end
				local consumed = claims(Shortcuts, seen)[1]
				if consumed then
					for _, run in ipairs(seen.queue) do run() end
				end
				helpers.assert_eq(seen.fired, reads < at and { "select_line@keyboard__" .. SLOT } or {}, at)
			end)
		end
	end)

	helpers.it("keyboard-physical: the gates live at delivery judge a physical claim", function()
		with_module({ [SLOT] = "select_line" }, function(Shortcuts, seen)
			local opts = seen.opts()
			helpers.assert_eq(claims(Shortcuts, seen, nil, opts), { true, SLOT })
			opts.admission = function() return { master = true, paused = false, inhibited = false } end
			seen.queue[1]()
			helpers.assert_eq(#seen.fired, 1)
		end)
	end)
end)
