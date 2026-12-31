--- tests/support/hotstrings/selected_output_world.lua

--- ==============================================================================
--- MODULE: Selected Output World (Linux suite)
--- DESCRIPTION:
--- Loads the real staged selected output over controllable layout, clipboard,
--- Broker and injector ports, so each admission can be retired on its own at a
--- chosen boundary. No desktop I/O and no native input happens here.
--- ==============================================================================
local Seams = require("tests.support.hotstrings.seams")
local Errors = require("diagnostics._generated.adapter_errors")

local M = {}

local STAGE_MODULE = "hotstrings.engine.selected_output"
local PASTE_KEY = 47
local NATIVE_KEY = 24




-- ====================================
-- ====================================
-- ======= 1/ Controlled Ports ========
-- ====================================
-- ====================================

--- Builds the layout adapter: a native plan for "ok", the clipboard otherwise.
local function layout_port(world)
	local layout = {}
	function layout.plan(text)
		world.at("plan:" .. text)
		if text == "" then
			if world.no_cohort then return nil end
			return {}, nil, world.seal_receipt
		end
		if text ~= "ok" then return nil, text end
		return { { keycode = NATIVE_KEY } }, nil, world.plan_receipt
	end
	function layout.plan_current(receipt, cached)
		world.at("plan_current")
		world.checked_receipts[#world.checked_receipts + 1] = receipt
		world.checked_modes[#world.checked_modes + 1] = cached
		return world.plan_is_current
	end
	function layout.plan_view()
		if world.no_view then return nil end
		return { { keycode = NATIVE_KEY } }
	end
	function layout.shortcut_keycode() return PASTE_KEY end
	return layout
end

--- Builds the clipboard adapter and the paste stage it hands out.
local function clipboard_port(world)
	local clipboard = {}
	function clipboard.paste_keycode()
		world.at("paste_keycode")
		return PASTE_KEY
	end
	function clipboard.new_paste_stage(text, _, key, admission)
		world.at("new_paste_stage")
		local stage = { text = text, key = key, admission = admission }
		world.clip = stage
		function stage.prepare()
			world.counts.clip_prepare = world.counts.clip_prepare + 1
			world.at("clip_prepare")
			return world.clip_prepares
		end
		function stage.paste(channel)
			world.at("paste")
			return channel.emit(PASTE_KEY, 1) == true
		end
		function stage.close()
			world.counts.clip_close = world.counts.clip_close + 1
			return world.clip_closes
		end
		return stage
	end
	return clipboard
end

--- Builds the Broker registry: one owner and its binding observer per channel.
local function broker_port(world)
	world.broker = { output_current = function()
		world.at("output_current")
		return world.output_live
	end }
	world.observer = function(exact) return world.bound and exact == world.broker end
	return { for_channel = function()
		if world.broker_gone then return nil end
		return world.broker, world.observer
	end }
end

--- Builds the injector ports: each transaction runs its body on a recording wire.
local function injector_ports(world)
	local function run(label, body, publication, _, data_attempt)
		world.runs[#world.runs + 1] = { label = label, publication = publication }
		world.at("run")
		local tx = {}
		function tx.emit(code, value, phase)
			if value == 1 and data_attempt then data_attempt(code, phase or Errors.REPLACEMENT_KEY_DOWN) end
			return true
		end
		function tx.channel()
			return { emit = function(code, value) return tx.emit(code, value, Errors.CLIPBOARD_PASTE_CHORD) end }
		end
		local ok, failure = pcall(body, tx)
		world.body_failure = not ok and tostring(failure) or nil
		return { ok = ok and world.commit_ok, cleanup_ok = world.commit_cleanup }
	end
	return {
		channel = world.channel,
		current_channel = function() return world.current_channel end,
		run = run,
		native = function(tx, _, plan)
			world.plan = plan
			world.at("native")
			if world.native_sends then tx.emit(NATIVE_KEY, 1) end
			return world.native_sends
		end,
		reselect = function() world.at("reselect") end,
		settle = function() world.at("settle") end,
		sleep = function() end,
	}
end




-- ==================================
-- ==================================
-- ======= 2/ World Lifetime ========
-- ==================================
-- ==================================

--- The controllable state of one case; `on[name]` runs once at that boundary.
local function new_world()
	local world = {
		live = true, sealed = true, output_live = true, bound = true, plan_is_current = true,
		clip_prepares = true, clip_closes = true, commit_ok = true, commit_cleanup = true, native_sends = true,
		plan_receipt = {}, seal_receipt = {}, checked_receipts = {}, checked_modes = {}, on = {}, runs = {},
		counts = { live = 0, cached = 0, clip_prepare = 0, clip_close = 0, planned = 0 },
	}
	world.channel = { emit = function() return true end, is_open = function() return true end }
	world.current_channel = world.channel
	function world.at(name)
		if name:sub(1, 5) == "plan:" then world.counts.planned = world.counts.planned + 1 end
		local hook = world.on[name]
		if hook then
			world.on[name] = nil
			hook()
		end
	end
	world.publication = {
		current = function()
			world.counts.live = world.counts.live + 1
			world.at("live")
			return world.live
		end,
		cached = function()
			world.counts.cached = world.counts.cached + 1
			world.at("cached")
			return world.sealed
		end,
	}
	return world
end

--- Runs `body(world, stage)` with the real stage module over controlled ports.
--- @param text string "ok" takes the native route, anything else the clipboard.
--- @param body function
function M.with(text, body)
	local world = new_world()
	world.layout, world.clipboard = layout_port(world), clipboard_port(world)
	local stubs = {
		["layouts.adapters.keyboard_layout"] = world.layout,
		["clipboard.adapters.clipboard"] = world.clipboard,
		["platform.input.modifier_broker"] = broker_port(world),
	}
	local previous = package.loaded[STAGE_MODULE]
	local ok, failure = pcall(Seams.with_modules, stubs, function()
		package.loaded[STAGE_MODULE] = nil
		world.module = require(STAGE_MODULE)
		body(world, world.module.new(text, world.publication, injector_ports(world)))
	end)
	package.loaded[STAGE_MODULE] = previous
	if not ok then error(failure, 0) end
end

return M
