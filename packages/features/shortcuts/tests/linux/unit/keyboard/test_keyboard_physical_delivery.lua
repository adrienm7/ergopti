--- tests/unit/shortcuts/keyboard/test_keyboard_physical_delivery.lua

--- ==============================================================================
--- MODULE: Keyboard Slots, Physical Keys And The ★ Key (Linux)
--- DESCRIPTION:
--- A slot bound to a physical key claims it only with a proven native source and
--- open gates, never against a logical chord of the same press; Super on the key
--- typing ★ runs its slot, the user's own claim on that key winning.
--- ==============================================================================

local helpers = require("tests.helpers")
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
