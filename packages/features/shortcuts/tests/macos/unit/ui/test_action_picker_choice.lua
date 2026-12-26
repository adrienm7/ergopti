--- tests/unit/shortcuts/ui/test_action_picker_choice.lua

--- ==============================================================================
--- MODULE: Action Picker Choice and Closing
--- DESCRIPTION:
--- A picker answers the chosen action once, chooses nothing when closed, keeps
--- the page open for every refusal and survives a window that will not go.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.support.shortcuts.action_picker_window_fixture")

local function count(h) return h.confirmed and #h.confirmed or 0 end

local function scripts(view, fragment)
	local found = {}
	for _, script in ipairs(view.evaluations) do
		if script:find(fragment, 1, true) then found[#found + 1] = script end
	end
	return found
end





-- ================================
-- ================================
-- ======= 1/ Page Messages =======
-- ================================
-- ================================

helpers.describe("action picker choice", function()
	helpers.it("answers the chosen action and its typed value once, then closes", function()
		with_picker(function(picker, h)
			h.open()
			h.post({ action = "confirm", id = "open_url", parameter = "https://a" })
			helpers.assert_eq(h.confirmed, { { "open_url", "https://a" } })
			helpers.assert_eq(h.callback_module, "action_picker")
			helpers.assert_eq(h.views[1].deleted, true)
			helpers.assert_nil(h.receiver)
			helpers.assert_eq(h.invalidations, 1, "discovery is retired with the window")
			helpers.assert_eq(picker.close(), true)
			helpers.assert_eq(h.invalidations, 1)
		end)
	end)

	helpers.it("ignores a value that is not a text", function()
		with_picker(function(_, h)
			h.open()
			h.post({ action = "confirm", id = "a", parameter = 5 })
			helpers.assert_eq(h.confirmed, { { "a" } })
		end)
	end)

	helpers.it("chooses nothing on cancel or on the window's close button", function()
		for _, how in ipairs({ "cancel", "native" }) do
			with_picker(function(_, h)
				h.open()
				local view = h.views[1]
				if how == "cancel" then h.post({ action = "cancel" }) else view.options.on_close() end
				helpers.assert_eq(count(h), 0, how)
				helpers.assert_nil(h.receiver, how)
				helpers.assert_eq(view.deleted, how == "cancel", how)
			end)
		end
	end)

	helpers.it("ignores messages that are not requests", function()
		with_picker(function(_, h)
			h.open()
			local view = h.views[1]
			local before = #view.evaluations
			for _, body in ipairs({ false, "confirm", 3, { id = "a" }, { action = "unknown", id = "a" } }) do
				h.post(body, view)
			end
			h.receiver("ready")
			helpers.assert_eq(count(h), 0)
			helpers.assert_eq(view.deleted, false)
			helpers.assert_eq(#view.evaluations, before)
		end)
	end)

	helpers.it("refuses a confirmation that names no action and stays open", function()
		with_picker(function(_, h)
			h.open()
			for _, id in ipairs({ "", 4, false }) do h.post({ action = "confirm", id = id }) end
			h.post({ action = "confirm" })
			helpers.assert_eq(count(h), 0)
			helpers.assert_eq(h.views[1].deleted, false)
			helpers.assert_true(h.logged("warn", "names no action"))
			h.post({ action = "confirm", id = "a" })
			helpers.assert_eq(count(h), 1)
		end)
	end)
end)

helpers.describe("action picker choice, part 2", function()
	helpers.it("keeps the page open when the caller refuses or fails, and retries", function()
		with_picker(function(_, h)
			local answers, calls = { "raise", false, true }, 0
			h.open(nil, function()
				calls = calls + 1
				local answer = table.remove(answers, 1)
				if answer == "raise" then error("refused") end
				return answer
			end)
			h.post({ action = "confirm", id = "a" })
			helpers.assert_eq(h.views[1].deleted, false)
			helpers.assert_eq(h.logged("warn", "confirmation was refused"), false)
			h.post({ action = "confirm", id = "a" })
			helpers.assert_eq(h.views[1].deleted, false)
			helpers.assert_true(h.logged("warn", "Action picker confirmation was refused"))
			h.post({ action = "confirm", id = "a" })
			helpers.assert_eq(calls, 3)
			helpers.assert_eq(h.views[1].deleted, true)
		end)
	end)

	helpers.it("runs one confirmation when the page repeats it meanwhile", function()
		with_picker(function(_, h)
			local calls = 0
			h.open(nil, function()
				calls = calls + 1
				if calls == 1 then h.post({ action = "confirm", id = "a" }) end
				return true
			end)
			h.post({ action = "confirm", id = "a" })
			helpers.assert_eq(calls, 1)
		end)
	end)

	helpers.it("never answers twice when the settled window refuses to close", function()
		with_picker(function(_, h)
			h.open()
			h.delete_mode = "refuse"
			h.post({ action = "confirm", id = "a" })
			helpers.assert_eq(h.views[1].deleted, false)
			h.delete_mode = nil
			h.post({ action = "confirm", id = "b" })
			helpers.assert_eq(count(h), 1)
			helpers.assert_eq(h.views[1].deleted, true)
		end)
	end)

	helpers.it("opens the workflow editor and binds the workflow it creates", function()
		with_picker(function(_, h)
			h.open()
			h.post({ action = "new_workflow" })
			helpers.assert_eq(h.views[1].deleted, true)
			helpers.assert_eq(count(h), 0)
			h.editor.on_created("w7")
			helpers.assert_eq(h.confirmed, { { "run_workflow", "w7" } })
		end)
	end)
end)

helpers.describe("action picker choice, part 3", function()
	helpers.it("ignores a message the window sends while it is being closed", function()
		with_picker(function(picker, h)
			h.open()
			local view = h.views[1]
			local native_delete = view.delete
			function view:delete()
				h.post({ action = "confirm", id = "late" }, self)
				h.post({ action = "ready" }, self)
				return native_delete(self)
			end
			local before = #view.evaluations
			picker.close()
			helpers.assert_eq(count(h), 0)
			helpers.assert_eq(#view.evaluations, before)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Program Selection =======
-- ====================================
-- ====================================

helpers.describe("action picker program selection", function()
	helpers.it("resolves a discovered program to its stored value", function()
		with_picker(function(_, h)
			h.open()
			h.resolution = "scalar"
			h.post({ action = "confirm", id = "run_program", providerKey = "k", programArguments = { "x" } })
			helpers.assert_eq(h.resolved, { key = "k", arguments = { "x" } })
			helpers.assert_eq(h.confirmed, { { "run_program", "scalar" } })
		end)
	end)

	helpers.it("tells the page a choice cannot be used and keeps it open", function()
		with_picker(function(_, h)
			h.open()
			local view = h.views[1]
			h.post({ action = "confirm", id = "run_program", providerKey = "automation:x" })
			h.post({ action = "confirm", id = "other", providerKey = "k" })
			helpers.assert_eq(count(h), 0)
			helpers.assert_eq(view.deleted, false)
			helpers.assert_eq(scripts(view, "programProviderRefused"),
				{ "programProviderRefused()", "programProviderRefused()" })
			h.post({ action = "confirm", id = "other" })
			helpers.assert_eq(count(h), 1, "the refusal did not leave the picker settling")
		end)
	end)

	helpers.it("shows the reason of a reserved program, quoted, for run_program only", function()
		with_picker(function(_, h)
			h.program_reason = 'Kept by "Shortcuts"'
			h.open()
			local view = h.views[1]
			h.post({ action = "confirm", id = "run_program", parameter = "p" })
			helpers.assert_eq(h.checked_program, "p")
			helpers.assert_eq(count(h), 0)
			helpers.assert_eq(scripts(view, "programProviderRefused"),
				{ 'programProviderRefused("Kept by \\"Shortcuts\\"")' })
			h.checked_program = nil
			h.post({ action = "confirm", id = "open_url", parameter = "p" })
			helpers.assert_nil(h.checked_program)
			helpers.assert_eq(count(h), 1)
		end)
		with_picker(function(_, h)
			h.program_reason = "never asked"
			h.open()
			h.post({ action = "confirm", id = "run_program" })
			helpers.assert_nil(h.checked_program, "no value, nothing to check")
			helpers.assert_eq(count(h), 1)
		end)
	end)

	helpers.it("keeps the picker open when the reason cannot be asked or encoded", function()
		for name, case in pairs({
			asked = { reason = function() error("x") end, log = "Program availability observation failed" },
			bytes = { reason = function() return "\255" end, log = "refusal could not be encoded" },
			shape = { reason = function() return 4 end, log = "refusal could not be encoded" },
		}) do
			with_picker(function(_, h)
				h.on_reason = case.reason
				h.open()
				local view = h.views[1]
				h.post({ action = "confirm", id = "run_program", parameter = "p" })
				helpers.assert_eq(count(h), 0, name)
				helpers.assert_eq(view.deleted, false, name)
				helpers.assert_eq(#scripts(view, "programProviderRefused"), 0, name)
				helpers.assert_true(h.logged("error", case.log), name)
				h.on_reason = nil
				h.post({ action = "confirm", id = "run_program", parameter = "p" })
				helpers.assert_eq(count(h), 1, name)
			end)
		end
	end)
end)

helpers.describe("action picker program selection, part 2", function()
	helpers.it("chooses nothing when the picker closes while the program is resolved", function()
		for _, hook in ipairs({ "on_resolve", "on_reason" }) do
			with_picker(function(picker, h)
				h.resolution, h.program_reason = "scalar", nil
				h.open()
				local view = h.views[1]
				h[hook] = function() picker.close() end
				local body = { action = "confirm", id = "run_program", providerKey = "k" }
				h.post(body)
				helpers.assert_eq(count(h), 0, hook)
				helpers.assert_eq(#scripts(view, "programProviderRefused"), 0, hook)
			end)
		end
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Native Ownership =======
-- ===================================
-- ===================================

helpers.describe("action picker window ownership", function()
	helpers.it("closes nothing when no picker is open", function()
		with_picker(function(picker, h)
			helpers.assert_eq(picker.close(), true)
			helpers.assert_eq(#h.views, 0)
		end)
	end)

	helpers.it("keeps a window that refuses to close until it goes", function()
		for _, mode in ipairs({ "throw", "refuse" }) do
			with_picker(function(picker, h)
				h.open()
				h.delete_mode = mode
				helpers.assert_eq(picker.close(), false, mode)
				helpers.assert_true(h.logged("error", "close did not commit"), mode)
				helpers.assert_eq(h.open(), false, "no successor over a live window")
				helpers.assert_true(h.logged("warn", "replacement refused"), mode)
				helpers.assert_true(h.logged("debug", "Replacing the open action picker"), mode)
				helpers.assert_eq(#h.views, 1, mode)
				h.delete_mode = nil
				helpers.assert_eq(picker.close(), true, mode)
				helpers.assert_eq(h.views[1].deleted, true, mode)
			end)
		end
	end)

	helpers.it("keeps the bridge callback cleanup until it is acknowledged", function()
		with_picker(function(picker, h)
			h.open()
			h.release_refused = true
			helpers.assert_eq(picker.close(), false)
			helpers.assert_true(h.logged("error", "callback cleanup remains pending"))
			helpers.assert_eq(h.invalidations, 0)
			h.release_refused = false
			helpers.assert_eq(picker.close(), true)
			helpers.assert_eq(h.invalidations, 1)
			helpers.assert_eq(h.open(), true)
		end)
	end)

	helpers.it("replaces an open picker so only the new caller is answered", function()
		with_picker(function(_, h)
			local first, second = {}, {}
			h.open(nil, function(id) first[#first + 1] = id end)
			h.open(nil, function(id) second[#second + 1] = id end)
			helpers.assert_eq(h.views[1].deleted, true)
			h.views[1].options.on_close()
			helpers.assert_eq(h.views[2].deleted, false)
			h.post({ action = "confirm", id = "a" })
			helpers.assert_eq(first, {})
			helpers.assert_eq(second, { "a" })
		end)
	end)
end)

helpers.describe("action picker window ownership, part 2", function()
	helpers.it("fails to open without a bridge, a size or a window, and can be retried", function()
		for name, case in pairs({
			controller = { flag = "controller_fails", log = "Error creating usercontent bridge" },
			bind = { flag = "bind_refused", log = "callback binding did not commit" },
			geometry = { flag = "no_geometry" },
			factory = { flag = "factory_refuses" },
		}) do
			with_picker(function(picker, h)
				h[case.flag] = true
				helpers.assert_eq(h.open(), false, name)
				helpers.assert_eq(#h.views, 0, name)
				if case.log then helpers.assert_true(h.logged("error", case.log), name) end
				helpers.assert_eq(h.logged("info", "Action picker opened"), false, name)
				h[case.flag] = false
				helpers.assert_eq(h.open(), true, name)
				helpers.assert_eq(picker.close(), true, name)
			end)
		end
	end)

	helpers.it("fails to open a window the bridge cannot be attached to", function()
		with_picker(function(_, h)
			local factory = package.loaded["core.ui.ui.builder"]
			factory.show_webview = function() return 12 end
			helpers.assert_eq(h.open(), false)
			helpers.assert_eq(h.logged("info", "Action picker opened"), false)
		end)
	end)

	helpers.it("deletes a window that arrives after the picker was closed", function()
		with_picker(function(picker, h)
			h.on_show = function() picker.close() end
			helpers.assert_eq(h.open(), false)
			helpers.assert_eq(h.views[1].deleted, true)
			helpers.assert_eq(h.logged("error", "candidate cleanup remains pending"), false)
		end)
		with_picker(function(picker, h)
			h.on_show = function() picker.close(); h.delete_mode = "refuse" end
			helpers.assert_eq(h.open(), false)
			helpers.assert_true(h.logged("error", "reentrant candidate cleanup remains pending"))
			helpers.assert_eq(h.open(), false, "the candidate still blocks a successor")
			h.delete_mode, h.on_show = nil, nil
			helpers.assert_eq(picker.close(), true)
			helpers.assert_eq(h.views[1].deleted, true)
		end)
	end)

	helpers.it("abandons the opening when discovery closes it", function()
		with_picker(function(picker, h)
			h.on_discover = function() picker.close() end
			helpers.assert_eq(h.open(), false)
			helpers.assert_eq(#h.views, 0)
			helpers.assert_eq(h.invalidations, 1)
		end)
	end)
end)
