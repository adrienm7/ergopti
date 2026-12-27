--- tests/unit/gestures/engine/actions/registry/test_native_switcher_source.lua

--- ==============================================================================
--- MODULE: The proof the native application switcher carries
--- DESCRIPTION:
--- The native switcher answers after the callback that asked for it. The
--- registry hands it a proof that the binding, its configuration file and its
--- owner are still those of the request. Each source of the proof is taken away
--- in turn, before the request and while it runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Registry = require("tests.support.gestures.registry_fixture")
local StepValue = require("shortcuts.engine.workflows.step_value")
local eq = helpers.assert_eq

local ACTION = "system_app_switcher"
local CONFIG = "/fixture/config/config.toml"
local OWNERS = {
	keyboard__primary_1 = "shortcuts.engine.keyboard_shortcuts",
	tap_key__left_shift = "shortcuts.engine.tap_keys",
	script__pause = "shortcuts.engine.script_control",
}

--- A registry whose configuration, slot owners and native switcher are scripted.
--- @param open function
--- @param configure function|nil Receives the desk before the first request.
--- @return table desk
local function open_desk(open, configure)
	local desk = {
		state = { ga = { [Registry.GESTURE] = ACTION } }, content = "source", status = "ok",
		snapshot = { status = "ok", content = "source" }, source_current = true, assigned = true,
		paths = {}, captures = {}, owners = {},
	}
	desk.world = open()
	package.loaded["settings.engine.preferences.preferences"] = {
		source_snapshot = function(path) desk.paths.snapshot = path; return desk.snapshot end,
		capture_source_delivery_guard = function(path)
			desk.paths.guard = path
			return function() return desk.source_current end
		end,
	}
	package.loaded["core.fs.adapters.file_system"].read_with_status = function(path)
		desk.paths.read = path
		if desk.on_read then desk.on_read() end
		return desk.content, desk.status
	end
	for _, name in pairs(OWNERS) do
		desk.owners[name] = { capture_action_delivery_guard = function(binding, action)
			desk.captures[#desk.captures + 1] = { name, binding, action }
			if desk.unassigned then return nil end
			return function() return desk.assigned end
		end }
		package.loaded[name] = desk.owners[name]
	end
	desk.native = Registry.install_owner("gestures.adapters.native_app_switcher_action", { "request" })
	if configure then configure(desk) end
	if desk.state then desk.world.actions.init(desk.state) end
	return desk
end

--- Requests the switcher and returns the proof it received.
local function request(desk, binding)
	eq(desk.world.run(ACTION, binding), desk.native.answers.request, "the switcher's own answer")
	local call = table.remove(desk.native.calls)
	desk.parent = call[1]
	return call[2]
end

--- A request that must be refused before the native switcher is asked.
local function expect_refused(desk, binding, why)
	eq(desk.world.run(ACTION, binding), false, why)
	desk.world.expect_line("error", "Native switcher refused")
	eq(#desk.native.calls, 0, why)
end

local function verdicts(proof) return { proof.current(), proof.cached() } end

helpers.describe("the native switcher's proof", function()
	Registry.it("holds while nothing changed, read from the one configuration file", function(open)
		local desk = open_desk(open)
		eq(verdicts(request(desk, Registry.GESTURE)), { true, true })
		eq(desk.parent, "gestures")
		eq(desk.paths, { snapshot = CONFIG, guard = CONFIG, read = CONFIG })
		eq(desk.captures, {}, "a gesture is proved by its own slot")
		desk.world.expect_quiet()
	end)

	Registry.it("asks the owner of the slot that was pressed", function(open)
		for binding, owner in pairs(OWNERS) do
			local desk = open_desk(open)
			eq(verdicts(request(desk, binding)), { true, true }, binding)
			eq(desk.captures, { { owner, binding, ACTION } })
			eq(desk.parent, binding:match("^script") and "gestures" or "shortcut_bindings")
		end
	end)

	Registry.it("follows a workflow step without a slot", function(open)
		local desk = open_desk(open)
		eq(verdicts(request(desk, StepValue.BINDING)), { true, true })
		eq(desk.captures, {})
	end)
end)

helpers.describe("the end of the native switcher's proof", function()
	Registry.it("ends when the slot is given another action", function(open)
		for binding in pairs(OWNERS) do
			local desk = open_desk(open)
			local proof = request(desk, binding)
			desk.assigned = false
			eq(verdicts(proof), { false, false }, binding)
		end
		local desk = open_desk(open)
		local proof = request(desk, Registry.GESTURE)
		desk.state.ga[Registry.GESTURE] = "mute"
		eq(verdicts(proof), { false, false })
	end)

	Registry.it("ends when the gesture table is replaced, even by an equal one", function(open)
		local desk = open_desk(open)
		local proof = request(desk, Registry.GESTURE)
		desk.state.ga = { [Registry.GESTURE] = ACTION }
		eq(verdicts(proof), { false, false })
	end)

	Registry.it("ends when the owner of the slot is reloaded or its proof replaced", function(open)
		for binding, name in pairs(OWNERS) do
			local desk = open_desk(open)
			local proof = request(desk, binding)
			package.loaded[name] = { capture_action_delivery_guard = desk.owners[name].capture_action_delivery_guard }
			eq(verdicts(proof), { false, false }, name .. " reloaded")
			package.loaded[name] = desk.owners[name]
			eq(verdicts(proof), { true, true })
			desk.owners[name].capture_action_delivery_guard = function() end
			eq(verdicts(proof), { false, false }, name .. " proof replaced")
		end
	end)

	Registry.it("ends when the registry itself is reloaded", function(open)
		local desk = open_desk(open)
		local proof = request(desk, Registry.GESTURE)
		package.loaded["gestures.engine.actions"] = {}
		eq(verdicts(proof), { false, false })
	end)

	Registry.it("ends when the source is retired", function(open)
		local desk = open_desk(open)
		local proof = request(desk, Registry.GESTURE)
		desk.source_current = false
		eq(verdicts(proof), { false, false })
	end)

	Registry.it("stays ended after a pause and a resume of its parent", function(open)
		local desk = open_desk(open)
		local paused = false
		desk.native.pause = function() paused = true; return true end
		desk.native.resume = function() paused = false; return true end
		desk.native.is_paused = function() return paused end
		desk.native.has_pending = function() return false end
		local proof = request(desk, Registry.GESTURE)
		eq(desk.world.actions.force_cleanup("gestures"), true)
		eq(verdicts(proof), { false, false })
		eq(desk.world.actions.resume_after_cleanup("gestures"), true)
		eq(verdicts(proof), { false, false })
	end)
end)

helpers.describe("the full check of the proof", function()
	Registry.it("refuses a file that changed, cannot be read, or changes under the read", function(open)
		local desk = open_desk(open)
		local proof = request(desk, Registry.GESTURE)
		desk.content = "edited"
		eq(verdicts(proof), { false, true })
		desk.content, desk.status = "source", "error"
		eq(verdicts(proof), { false, true })
		desk.status = "ok"
		eq(verdicts(proof), { true, true })
		desk.on_read = function() desk.source_current = false end
		eq(proof.current(), false)
	end)

	Registry.it("refuses while its parent is paused, without reading the file", function(open)
		local desk = open_desk(open)
		local proof = request(desk, Registry.GESTURE)
		desk.paths.read = nil
		desk.world.calls.controls.aux_paused_query_mode = "true"
		eq(verdicts(proof), { false, true })
		eq(desk.paths.read, nil)
	end)
end)

helpers.describe("a native switcher request without a source", function()
	Registry.it("is refused when the configuration is not the acknowledged one", function(open)
		for why, spoil in pairs({
			["no snapshot"] = function(desk) desk.snapshot = nil end,
			["an outdated snapshot"] = function(desk) desk.snapshot = { status = "stale", content = "source" } end,
			["a snapshot without text"] = function(desk)
				desk.snapshot = { status = "ok", content = 42 }
				desk.content = 42
			end,
			["an edited file"] = function(desk) desk.content = "edited" end,
			["a retired source"] = function(desk) desk.source_current = false end,
		}) do
			expect_refused(open_desk(open, spoil), Registry.GESTURE, why)
		end
	end)

	Registry.it("is refused when no owner vouches for the binding", function(open)
		for binding, name in pairs(OWNERS) do
			expect_refused(open_desk(open, function(desk) desk.unassigned = true end), binding, "unassigned slot")
			expect_refused(open_desk(open, function() package.loaded[name] = nil end), binding, "owner not loaded")
			expect_refused(open_desk(open, function() package.loaded[name] = {} end), binding, "owner without a proof")
		end
		for why, spoil in pairs({
			["another action"] = function(desk) desk.state.ga[Registry.GESTURE] = "mute" end,
			["no gesture table"] = function(desk) desk.state.ga = nil end,
			["no state"] = function(desk) desk.state = nil end,
		}) do
			expect_refused(open_desk(open, spoil), Registry.GESTURE, why)
		end
	end)

	Registry.it("is refused without a binding name", function(open)
		-- Even a gesture table with such keys proves nothing: no slot has that name.
		expect_refused(open_desk(open, function(desk) desk.state.ga[""] = ACTION end), "", "empty name")
		expect_refused(open_desk(open, function(desk) desk.state.ga[7] = ACTION end), 7, "not a name")
	end)
end)
