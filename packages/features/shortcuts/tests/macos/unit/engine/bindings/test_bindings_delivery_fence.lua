--- tests/unit/shortcuts/engine/bindings/test_bindings_delivery_fence.lua

--- ==============================================================================
--- MODULE: Shortcut Bindings Delivery Fence
--- DESCRIPTION:
--- Every native hotkey callback asks one question before it acts. These cases
--- keep the question's answer through refused, rejected, superseded and
--- interrupted lifecycle calls.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.bindings.bindings_desk")

local WRAP = "wrap_text_if_selected"
local RELEASE = WRAP .. ".release"
local FACTORY = WRAP .. ".factory"

--- Runs a scenario over a started layer, with the fence its wrap tap asks.
--- @param scenario function Receives (bindings, desk, admitted).
local function fenced(scenario)
	Desk.started(nil, function(bindings, desk)
		scenario(bindings, desk, desk.live[WRAP].args[2])
	end)
end

--- Runs a callback once, the next time a boundary is reached.
local function once(desk, key, callback)
	desk.hooks[key] = function()
		desk.hooks[key] = nil
		callback()
	end
end

--- Makes the next release of the wrap tap raise out of the registry.
local function raise_on_next_release(desk)
	local native = desk.live[WRAP]
	local delete = native.delete
	native.delete = nil
	setmetatable(native, { __index = function(handle, key)
		if key ~= "delete" then return nil end
		rawset(handle, "delete", delete)
		setmetatable(handle, nil)
		error("HANDLE_LOOKUP_RAISED")
	end })
end

helpers.describe("bindings delivery: closed while a start is unfinished", function()
	helpers.it("delivers nothing while the factories of a start run", function()
		fenced(function(bindings, desk, admitted)
			bindings.stop()
			local during
			once(desk, FACTORY, function() during = admitted() end)
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(during, false)
			helpers.assert_eq(admitted(), true)
		end)
	end)

	helpers.it("stays closed after a start nested in a factory is refused", function()
		fenced(function(bindings, desk, admitted)
			bindings.stop()
			local nested, during
			once(desk, FACTORY, function()
				nested = bindings.start()
				during = admitted()
			end)
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(during, false)
		end)
	end)

	helpers.it("closes delivery for a start refused while the running layer reconciles", function()
		fenced(function(bindings, _, admitted)
			local logger = package.loaded["core.logger.engine.logger"]
			local nested, during
			logger.debug = function(_, message)
				if message:find("already active", 1, true) and nested == nil then
					nested = false
					nested = bindings.start()
					during = admitted()
				end
			end
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(during, false)
			helpers.assert_eq(admitted(), true)
		end)
	end)

	helpers.it("leaves a rejected start closed once the pause admission is released", function()
		fenced(function(bindings, desk, admitted)
			bindings.stop()
			once(desk, FACTORY, function() bindings.pause() end)
			helpers.assert_eq(bindings.start(), false)
			bindings.release_pause_admission()
			helpers.assert_eq(admitted(), false)
		end)
	end)

	helpers.it("rejects a start around a newer one and leaves nothing running", function()
		fenced(function(bindings, desk, admitted)
			bindings.stop()
			local nested
			once(desk, FACTORY, function()
				bindings.pause()
				bindings.release_pause_admission()
				nested = bindings.start()
			end)
			helpers.assert_eq(bindings.start(), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(bindings.is_started(), false)
			helpers.assert_eq(admitted(), false)
		end)
	end)
end)

helpers.describe("bindings delivery: closed by every release", function()
	for _, edge in ipairs({ "pause", "pause_hotkeys_only" }) do
		helpers.it("stays closed after " .. edge .. " when only the admission is released", function()
			fenced(function(bindings, _, admitted)
				bindings[edge]()
				bindings.release_pause_admission()
				helpers.assert_eq(admitted(), false)
			end)
		end)
	end

	helpers.it("stays closed after a resume that only cleans up", function()
		fenced(function(bindings, _, admitted)
			bindings.stop()
			bindings.pause()
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(admitted(), false)
		end)
	end)

	--- Leaves a stopped layer whose release callback had called start() again.
	local function stop_around_a_start(bindings, desk)
		once(desk, RELEASE, function() bindings.start() end)
		helpers.assert_eq(bindings.stop(), true)
		helpers.assert_eq(bindings.is_started(), false)
	end

	helpers.it("closes before the next start even after a start during a stop", function()
		fenced(function(bindings, desk, admitted)
			stop_around_a_start(bindings, desk)
			local during
			once(desk, FACTORY, function() during = admitted() end)
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(during, false)
		end)
	end)

	helpers.it("closes at a cleanup resume even after a start during a stop", function()
		fenced(function(bindings, desk, admitted)
			stop_around_a_start(bindings, desk)
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(admitted(), false)
		end)
	end)
end)

helpers.describe("bindings delivery: reopened after an interrupted release", function()
	--- Leaves a layer still marked started whose delivery is closed.
	local function interrupt(bindings, desk, edge)
		raise_on_next_release(desk)
		helpers.assert_eq(pcall(bindings[edge]), false)
		helpers.assert_eq(bindings.is_started(), true)
	end

	helpers.it("reopens delivery on the resume of an interrupted layout pause", function()
		fenced(function(bindings, desk, admitted)
			interrupt(bindings, desk, "pause_hotkeys_only")
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(admitted(), true)
		end)
	end)

	helpers.it("reopens delivery on a start after an interrupted pause", function()
		fenced(function(bindings, desk, admitted)
			interrupt(bindings, desk, "pause_hotkeys_only")
			bindings.release_pause_admission()
			helpers.assert_eq(bindings.start(), true)
			helpers.assert_eq(admitted(), true)
		end)
	end)

	for _, case in ipairs({
		{ name = "start", run = function(bindings) return bindings.start() end },
		{ name = "rebind", run = function(bindings) return bindings.rebind() end },
	}) do
		helpers.it("forgets the pause snapshot once a " .. case.name .. " takes the layer over", function()
			fenced(function(bindings, desk)
				interrupt(bindings, desk, "pause")
				bindings.release_pause_admission()
				helpers.assert_eq(case.run(bindings), true)
				Desk.take(desk)
				helpers.assert_eq(bindings.resume_after_pause(), true)
				helpers.assert_eq(Desk.take(desk), "", "no snapshot is left to restore")
			end)
		end)
	end

	helpers.it("keeps the snapshot through a resume that finds the layer running", function()
		fenced(function(bindings, desk)
			interrupt(bindings, desk, "pause")
			desk.answers["awake.resume_awake"] = false
			helpers.assert_eq(bindings.resume_after_pause(), false)
			desk.answers["awake.resume_awake"] = nil
			helpers.assert_eq(bindings.resume_after_pause(), true)
			helpers.assert_eq(bindings.is_started(), true, "the retry restores the layer")
		end)
	end)
end)
