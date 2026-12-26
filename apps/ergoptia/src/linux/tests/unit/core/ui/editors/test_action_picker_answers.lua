--- tests/unit/core/ui/editors/test_action_picker_answers.lua

--- ==============================================================================
--- MODULE: Action Picker Answers (Linux)
--- DESCRIPTION:
--- What the user answers in the picker: a pick reaches its binding once with the
--- value collected for it, a refused pick leaves the picker open, a cancel picks
--- nothing, and « New workflow… » binds the workflow saved in the editor.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.unit.core.ui.editors.action_picker_window").with_picker

local MANAGER = "core.ui.ui.webview_manager"

--- A page context whose close answers what the case wants.
local function context(fixture, answer)
	return { close_owned_window = function()
		fixture.context_closes = (fixture.context_closes or 0) + 1
		return answer
	end }
end

helpers.describe("action picker confirmation (Linux)", function()
	helpers.it("gives the binding the action, the daemon's state and the value once, and closes", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			local message = { action = "confirm", id = "send_text", parameter = "hello" }
			helpers.assert_eq(fixture.post(message, context(fixture, true)), nil)
			fixture.post(message, context(fixture, true))
			helpers.assert_eq(#fixture.picks, 1)
			helpers.assert_eq({ fixture.picks[1].id, fixture.picks[1].parameter }, { "send_text", "hello" })
			helpers.assert_true(fixture.picks[1].state == fixture.state)
			helpers.assert_eq({ fixture.context_closes, #fixture.hides }, { 1, 0 })
			helpers.assert_eq({ bridge.is_open(), bridge.pending_opts == nil, fixture.owners[1].retired }, { false, true, 1 })
			helpers.assert_eq(fixture.logged("info bridge.action_picker Action picker confirmed: send_text"), 2)
		end)
	end)

	helpers.it("closes through the manager when the page gives no way to close itself", function()
		for _, given in ipairs({ false, { close_owned_window = true } }) do
			with_picker(function(bridge, fixture)
				fixture.open("First")
				fixture.post({ action = "confirm", id = "copy" }, given or nil)
				helpers.assert_eq(fixture.hides, { "action_picker" })
				helpers.assert_eq(bridge.is_open(), false)
			end)
		end
	end)

	helpers.it("resolves the program chosen in the page", function()
		with_picker(function(_, fixture)
			fixture.open("First")
			fixture.post({ action = "confirm", id = "run_program", providerKey = "choice-1" })
			helpers.assert_eq(fixture.picks[1].parameter, "resolved choice-1")
		end)
	end)

	helpers.it("tells the page when the chosen program is gone, and can pick again", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			for refusals = 1, 2 do
				fixture.post({ action = "confirm", id = "run_program", providerKey = "gone" })
				helpers.assert_eq(#fixture.scripts, refusals)
				helpers.assert_eq(fixture.scripts[refusals], { app = "action_picker", script = "programProviderRefused()" })
			end
			helpers.assert_eq({ #fixture.picks, bridge.is_open() }, { 0, true })
			fixture.post({ action = "confirm", id = "copy" })
			helpers.assert_eq(fixture.picks[1].id, "copy")
		end)
	end)

	for name, break_manager in pairs({
		["cannot evaluate a script"] = function(fixture) fixture.manager.eval_js = nil end,
		["cannot load"] = function()
			package.loaded[MANAGER] = nil
			package.preload[MANAGER] = function() error("no such module") end
		end,
	}) do
		helpers.it("keeps the session of a refused program under a manager that " .. name, function()
			with_picker(function(bridge, fixture)
				fixture.open("First")
				break_manager(fixture)
				helpers.assert_eq(fixture.post({ action = "confirm", id = "run_program", providerKey = "gone" }), nil)
				helpers.assert_eq(bridge.is_open(), true)
				fixture.post({ action = "confirm", id = "copy" }, context(fixture, true))
				helpers.assert_eq(#fixture.picks, 1)
			end)
		end)
	end
end)

helpers.describe("action picker confirmation that is refused (Linux)", function()
	helpers.it("refuses a confirmation that names no action, and says so", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			for index, id in ipairs({ "", 7, false }) do
				helpers.assert_eq(fixture.post({ action = "confirm", id = id }), nil)
				helpers.assert_eq(fixture.logged("warn bridge.action_picker Refused a confirmation that names no action"), index)
			end
			helpers.assert_eq({ #fixture.picks, bridge.is_open() }, { 0, true })
		end)
	end)

	helpers.it("stays open when the binding refuses the action, which can be picked again", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			fixture.answer = false
			fixture.post({ action = "confirm", id = "copy" })
			helpers.assert_eq(fixture.logged(
				"warn bridge.action_picker Action picker confirmation was refused; keeping the session open."), 1)
			helpers.assert_eq({ bridge.is_open(), #fixture.hides }, { true, 0 })
			fixture.answer = nil
			fixture.post({ action = "confirm", id = "paste" })
			helpers.assert_eq({ #fixture.picks, bridge.is_open() }, { 2, false })
		end)
	end)

	helpers.it("stays open when the binding raises, which can be picked again", function()
		with_picker(function(bridge, fixture)
			local calls = 0
			bridge.open({ items = {} }, function()
				calls = calls + 1
				if calls == 1 then error("private detail") end
			end)
			fixture.post({ action = "confirm", id = "copy" })
			helpers.assert_eq({ bridge.is_open(), #fixture.hides }, { true, 0 })
			helpers.assert_eq(fixture.logged("error bridge.action_picker Action picker confirmation callback failed; details withheld."), 1)
			fixture.post({ action = "confirm", id = "copy" })
			helpers.assert_eq({ calls, bridge.is_open() }, { 2, false })
		end)
	end)
end)

helpers.describe("action picker confirmation, reentered (Linux)", function()
	for _, nested in ipairs({ "confirm", "cancel", "new_workflow" }) do
		helpers.it("ignores a " .. nested .. " that arrives while the pick is being applied", function()
			local editor_opened = 0
			with_picker(function(bridge, fixture)
				local picks, cancelled = 0, 0
				bridge.open({ items = {} }, function()
					picks = picks + 1
					if picks < 3 then fixture.post({ action = nested, id = "copy" }) end
				end, function() cancelled = cancelled + 1 end)
				fixture.post({ action = "confirm", id = "copy" })
				helpers.assert_eq({ picks, cancelled, editor_opened, #fixture.hides }, { 1, 0, 0, 1 })
			end, { ["shortcuts.ui.user_workflows_bridge"] = { open = function() editor_opened = editor_opened + 1 end } })
		end)
	end

	helpers.it("leaves the picker its binding opened", function()
		with_picker(function(bridge, fixture)
			bridge.open({ items = {} }, function() fixture.open("Next") end)
			fixture.post({ action = "confirm", id = "copy" })
			helpers.assert_eq({ bridge.is_open(), bridge.pending_opts.title, fixture.visible }, { true, "Next", true })
			helpers.assert_eq({ #fixture.hides, fixture.owners[2].retired }, { 1, 0 })
		end)
	end)

	helpers.it("gives nothing to a binding replaced while its program was resolved", function()
		for _, resolved in ipairs({ "resolved", false }) do
			with_picker(function(bridge, fixture)
				fixture.open("First")
				fixture.owners[1].resolve = function()
					fixture.open("Next")
					return resolved or nil
				end
				fixture.post({ action = "confirm", id = "run_program", providerKey = "choice-1" })
				helpers.assert_eq({ #fixture.picks, #fixture.scripts, bridge.pending_opts.title }, { 0, 0, "Next" })
			end)
		end
	end)

	helpers.it("reaches the module's own callback when no binding is open", function()
		with_picker(function(bridge, fixture)
			local seen = {}
			helpers.assert_eq(fixture.post({ action = "confirm", id = "copy" }), nil)
			bridge.on_confirm = function(id, state)
				seen[#seen + 1] = { id, state == fixture.state }
				error("contained")
			end
			helpers.assert_eq(fixture.post({ action = "confirm", id = "copy" }), nil)
			helpers.assert_eq(seen, { { "copy", true } })
		end)
	end)
end)

helpers.describe("action picker cancel (Linux)", function()
	helpers.it("tells the binding once, with the daemon's state, and closes", function()
		with_picker(function(bridge, fixture)
			local states = {}
			fixture.open("First", nil, function(state)
				states[#states + 1] = state == fixture.state
				fixture.post({ action = "cancel" })
				fixture.post({ action = "confirm", id = "copy" })
				error("contained")
			end)
			helpers.assert_eq(fixture.post({ action = "cancel" }, context(fixture, true)), nil)
			helpers.assert_eq(states, { true })
			helpers.assert_eq({ #fixture.picks, fixture.context_closes, #fixture.hides, bridge.is_open() }, { 0, 1, 0, false })
			helpers.assert_eq(fixture.logged("info bridge.action_picker Action picker canceled."), 2)
		end)
	end)

	helpers.it("leaves the picker its binding opened when told", function()
		with_picker(function(bridge, fixture)
			fixture.open("First", nil, function() fixture.open("Next") end)
			fixture.post({ action = "cancel" })
			helpers.assert_eq({ bridge.is_open(), fixture.visible, #fixture.hides, fixture.owners[2].retired }, { true, true, 1, 0 })
		end)
	end)

	helpers.it("closes when the binding asked for no cancel", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			fixture.post({ action = "cancel" })
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("reaches the module's own callback when no binding is open", function()
		with_picker(function(bridge, fixture)
			local seen = 0
			helpers.assert_eq(fixture.post({ action = "cancel" }), nil)
			bridge.on_cancel = function(state)
				seen = seen + (state == fixture.state and 1 or 10)
				error("contained")
			end
			helpers.assert_eq(fixture.post({ action = "cancel" }), nil)
			helpers.assert_eq(seen, 1)
		end)
	end)
end)

helpers.describe("action picker whose window refuses to close (Linux)", function()
	for _, first in ipairs({ "confirm", "cancel" }) do
		for _, second in ipairs({ "confirm", "cancel" }) do
			helpers.it("closes at the " .. second .. " after a " .. first .. ", without answering twice", function()
				with_picker(function(bridge, fixture)
					local cancelled = 0
					fixture.open("First", nil, function() cancelled = cancelled + 1 end)
					fixture.post({ action = first, id = "copy" }, context(fixture, 1))
					helpers.assert_eq({ bridge.is_open(), fixture.owners[1].retired }, { true, 0 })
					helpers.assert_eq(bridge.pending_opts.title, "First")
					helpers.assert_eq(fixture.logged("error bridge.action_picker Action picker close refused; exact session 1 retained."), 1)
					fixture.post({ action = second, id = "copy" }, context(fixture, true))
					helpers.assert_eq({ bridge.is_open(), fixture.context_closes, #fixture.hides }, { false, 2, 0 })
					helpers.assert_eq({ #fixture.picks, cancelled }, first == "confirm" and { 1, 0 } or { 0, 1 })
				end)
			end)
		end
	end

	for name, break_manager in pairs({
		["refuses"] = function(fixture) fixture.manager.hide = function() end end,
		["cannot hide any more"] = function(fixture) fixture.manager.hide = nil end,
		["cannot load"] = function()
			package.loaded[MANAGER] = nil
			package.preload[MANAGER] = function() error("no such module") end
		end,
	}) do
		helpers.it("keeps the session when the manager " .. name, function()
			with_picker(function(bridge, fixture)
				fixture.open("First")
				break_manager(fixture)
				fixture.post({ action = "cancel" })
				helpers.assert_eq(bridge.is_open(), true)
				helpers.assert_eq(fixture.logged("exact session 1 retained."), 1)
			end)
		end)
	end

	helpers.it("takes a later title-bar close for the end of the session, not for a second cancel request", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			fixture.post({ action = "confirm", id = "copy" }, context(fixture, false))
			bridge.on_window_closed(1)
			helpers.assert_eq({ bridge.is_open(), fixture.owners[1].retired }, { false, 1 })
		end)
	end)

	helpers.it("ignores the close notice its own close raises", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			fixture.post({ action = "confirm", id = "copy" }, { close_owned_window = function()
				bridge.on_window_closed(1)
				helpers.assert_eq(bridge.is_open(), true)
				return true
			end })
			helpers.assert_eq({ bridge.is_open(), fixture.owners[1].retired }, { false, 1 })
			helpers.assert_eq(fixture.logged("closed by its window"), 0)
		end)
	end)

	helpers.it("keeps the picker opened while the discovery of the closed one retires", function()
		with_picker(function(bridge, fixture)
			fixture.open("First")
			fixture.owners[1].invalidate = function()
				fixture.open("Next")
				return true
			end
			fixture.post({ action = "confirm", id = "copy" })
			helpers.assert_eq({ bridge.is_open(), bridge.pending_opts and bridge.pending_opts.title }, { true, "Next" })
		end)
	end)
end)

helpers.describe("action picker « New workflow… » (Linux)", function()
	--- Runs a case with the workflow editor's opener recorded.
	local function with_editor(run)
		local opened = {}
		with_picker(function(bridge, fixture) run(bridge, fixture, opened) end, {
			["shortcuts.ui.user_workflows_bridge"] = { open = function(state, opts) opened[#opened + 1] = { state = state, opts = opts } end },
		})
	end

	helpers.it("closes the picker and binds the workflow the editor saves", function()
		with_editor(function(bridge, fixture, opened)
			local cancelled = 0
			fixture.open("First", nil, function() cancelled = cancelled + 1 end)
			helpers.assert_eq(fixture.post({ action = "new_workflow" }, context(fixture, true)), nil)
			helpers.assert_eq({ bridge.is_open(), fixture.context_closes, #opened, #fixture.picks }, { false, 1, 1, 0 })
			helpers.assert_true(opened[1].state == fixture.state)
			opened[1].opts.on_created("wf_7")
			helpers.assert_eq({ fixture.picks[1].id, fixture.picks[1].parameter, cancelled }, { "run_workflow", "wf_7", 0 })
			helpers.assert_true(fixture.picks[1].state == fixture.state)
			helpers.assert_eq(fixture.logged("info bridge.action_picker Action picker asked for a new workflow."), 1)
			helpers.assert_eq(fixture.logged("error"), 0)
		end)
	end)

	helpers.it("withholds the detail of a binding that raises", function()
		with_editor(function(bridge, fixture, opened)
			bridge.open({ items = {} }, function() error("private detail") end)
			fixture.post({ action = "new_workflow" })
			opened[1].opts.on_created("wf_7")
			helpers.assert_eq(fixture.logged("error bridge.action_picker The new workflow could not be bound; details withheld."), 1)
		end)
	end)

	helpers.it("opens no editor without a binding, or for one already answered", function()
		with_editor(function(_, fixture, opened)
			helpers.assert_eq(fixture.post({ action = "new_workflow" }), nil)
			for _, answer in ipairs({ "confirm", "cancel" }) do
				fixture.open("First")
				fixture.post({ action = answer, id = "copy" }, context(fixture, false))
				fixture.post({ action = "new_workflow" }, context(fixture, false))
			end
			helpers.assert_eq(#opened, 0)
		end)
	end)

	helpers.it("answers nothing more in a picker whose window stayed after the request", function()
		with_editor(function(bridge, fixture, opened)
			fixture.open("First")
			fixture.post({ action = "new_workflow" }, context(fixture, false))
			fixture.post({ action = "confirm", id = "copy" }, context(fixture, true))
			helpers.assert_eq({ #opened, #fixture.picks, bridge.is_open() }, { 1, 0, false })
		end)
	end)
end)
