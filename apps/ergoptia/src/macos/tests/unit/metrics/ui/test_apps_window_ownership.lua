--- tests/unit/metrics/ui/test_apps_window_ownership.lua

--- ==============================================================================
--- MODULE: Apps Dashboard Window Ownership
--- DESCRIPTION:
--- Opening, closing, refusing and retrying the application time dashboard: the
--- window it holds is released or kept for a retry, never lost, and nothing of
--- a closed window acts again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.metrics.ui.apps_desk")

--- A native window whose raise and focus calls can be made to fail.
local function native_window(failing)
	local window = { id = function() return 7 end }
	for _, name in ipairs({ "raise", "focus" }) do
		window[name] = function()
			if failing == name then error(name .. " refused") end
		end
	end
	return window
end

helpers.describe("apps dashboard window: closing", function()
	helpers.it("releases the window, its callback and every pending step", function()
		Desk.open(function(dashboard, desk)
			local view = desk.view()
			helpers.assert_true(dashboard.window() == view)
			helpers.assert_eq(dashboard.close(), true)
			helpers.assert_nil(dashboard.window())
			helpers.assert_eq(view.deleted, 1)
			helpers.assert_eq(desk.released, 1)
			desk.settle()
			desk.send({ action = "pick" })
			helpers.assert_eq(#desk.evaluations, 0)
			helpers.assert_eq(#desk.timers, 0)
			helpers.assert_eq(dashboard.close(), true, "closing twice is harmless")
		end)
	end)

	helpers.it("does the same when the user closes the window, and opens anew", function()
		Desk.open(function(dashboard, desk)
			local first = desk.view()
			first.options.on_close()
			helpers.assert_nil(dashboard.window())
			helpers.assert_eq(desk.released, 1)
			helpers.assert_eq(dashboard.push_live_update(), false)
			helpers.assert_eq(dashboard.show(), true)
			helpers.assert_eq(#desk.views, 2)
			first.options.on_close()
			helpers.assert_true(dashboard.window() == desk.view(), "a retired window cannot close its successor")
			helpers.assert_eq(desk.subscriptions, 1)
		end)
	end)

	helpers.it("brings an open dashboard forward instead of opening a second one", function()
		Desk.open(function(dashboard, desk)
			helpers.assert_eq(dashboard.show(), true)
			helpers.assert_eq(#desk.views, 1)
			helpers.assert_eq(desk.focus_requests, 1)
		end)
	end)

	helpers.it("keeps a window the system refuses to delete, and deletes it on retry", function()
		Desk.open(function(dashboard, desk)
			desk.delete_refused = true
			helpers.assert_eq(dashboard.close(), false)
			helpers.assert_true(dashboard.window() == desk.view())
			desk.delete_refused = false
			helpers.assert_eq(dashboard.close(), true)
			helpers.assert_nil(dashboard.window())
		end)
	end)

	helpers.it("reports a timer it could not stop and refuses to reopen until it stops", function()
		Desk.open(function(dashboard, desk)
			desk.cancel_refused = true
			helpers.assert_eq(dashboard.close(), false)
			helpers.assert_true(Desk.logged(desk, "error", "explicit close retained timer cleanup debt"))
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_true(Desk.logged(desk, "error", "prior timer cleanup remains pending"))
			desk.cancel_refused = false
			helpers.assert_eq(dashboard.show(), true)
		end)
	end)

	helpers.it("refuses to reopen while a chooser cannot be deleted", function()
		Desk.open(function(dashboard, desk)
			dashboard.prompt_category("Code", "Work", 1)
			desk.chooser_delete_refused = true
			helpers.assert_eq(dashboard.close(), false)
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_true(Desk.logged(desk, "error", "prior chooser cleanup remains pending"))
			helpers.assert_eq(#desk.views, 1)
			desk.chooser_delete_refused = false
			helpers.assert_eq(dashboard.show(), true)
		end)
	end)

end)

helpers.describe("apps dashboard window: its callback release", function()
	helpers.it("refuses to close or reopen from inside its own callback release", function()
		Desk.load(function(dashboard, desk)
			local answers = {}
			desk.on_set_callback = function(receiver)
				if receiver ~= nil or answers[1] ~= nil then return end
				answers[1] = dashboard.close()
				answers[2] = dashboard.show()
			end
			helpers.assert_eq(dashboard.show(), true)
			helpers.assert_eq(dashboard.close(), true)
			helpers.assert_eq(answers, { false, false })
			helpers.assert_eq(#desk.views, 1)
		end)
	end)

	helpers.it("keeps a callback the system refuses to release until it does", function()
		local refused, controllers = true, 0
		Desk.open(function(dashboard, desk)
			helpers.assert_eq(dashboard.close(), false)
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(controllers, 1)
			refused = false
			helpers.assert_eq(dashboard.show(), true)
			helpers.assert_eq(controllers, 2)
			helpers.assert_eq(#desk.views, 2)
		end, { usercontent = function()
			controllers = controllers + 1
			return { setCallback = function(self, receiver)
				if receiver == nil and refused then return nil end
				return self
			end }
		end })
	end)
end)

helpers.describe("apps dashboard window: a refused opening", function()
	for label, spec in pairs({
		["missing assets"] = { assets_missing = true },
		["a refused ingest subscription"] = { subscribe = function() return false end },
		["a failing ingest subscription"] = { subscribe = function() error("no journal") end },
		["no script bridge"] = { usercontent = function() return nil end },
		["a bridge without callbacks"] = { usercontent = function() return {} end },
		["a refused bridge callback"] = { usercontent = function()
			return { setCallback = function() return nil end }
		end },
		["a failing window factory"] = { during_create = function() error("no window") end },
		["a close during creation"] = { during_create = function(options) options.on_close() end },
	}) do
		helpers.it("opens nothing with " .. label, function()
			Desk.load(function(dashboard, desk)
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_nil(dashboard.window())
				helpers.assert_eq(#desk.logs.success, 0)
				helpers.assert_true(#desk.logs.error > 0)
				for _, view in ipairs(desk.views) do
					if label == "a close during creation" then helpers.assert_eq(view.deleted, 1) end
				end
			end, spec)
		end)
	end

	for refused, step in pairs({ [1] = "focus timer 1", [4] = "focus timer 4", [5] = "bootstrap timer" }) do
		helpers.it("deletes the window when the " .. step .. " is refused", function()
			local armed = 0
			Desk.load(function(dashboard, desk)
				desk.on_after = function()
					armed = armed + 1
					if armed == refused then return nil, false end
				end
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_eq(desk.view().deleted, 1)
				helpers.assert_true(Desk.logged(desk, "error", "startup failed during " .. step))
			end)
		end)
	end

	helpers.it("keeps a window it cannot delete after a refused opening, and retries", function()
		Desk.load(function(dashboard, desk)
			desk.on_after = function() return nil, false end
			desk.delete_refused = true
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_true(Desk.logged(desk, "error", "candidate delete failed during focus timer 1"))
			desk.on_after = nil
			helpers.assert_eq(dashboard.show(), false)
			helpers.assert_eq(dashboard.close(), false)
			helpers.assert_eq(#desk.views, 1)
			desk.delete_refused = false
			helpers.assert_eq(dashboard.show(), true)
			helpers.assert_eq(desk.views[1].deleted, 1)
		end)
	end)

	for label, spec in pairs({
		["shown"] = { show_raises = true },
		["raised"] = { native_window = native_window("raise") },
		["focused"] = { native_window = native_window("focus") },
	}) do
		helpers.it("closes a window that cannot be " .. label, function()
			Desk.load(function(dashboard, desk)
				helpers.assert_eq(dashboard.show(), false)
				helpers.assert_nil(dashboard.window())
				helpers.assert_eq(desk.view().deleted, 1)
			end, spec)
		end)
	end
end)

helpers.describe("apps dashboard window: steps refused after opening", function()
	--- Refuses the nth timer armed once the window is open, then runs the desk.
	local function refuse_after_open(nth, step, spec)
		Desk.open(function(dashboard, desk)
			local armed = 0
			desk.on_after = function()
				armed = armed + 1
				if armed == nth then return nil, false end
			end
			desk.page = spec and spec.page
			desk.settle()
			helpers.assert_true(Desk.logged(desk, "error", step .. " timer was not committed"),
				table.concat(desk.logs.error, " | "))
			if step ~= "Apps dashboard disk cache save" then
				helpers.assert_nil(dashboard.window(), "a window that cannot fill itself is closed")
			end
		end)
	end

	for nth, step in ipairs({
		"Apps dashboard fresh-data load", "Apps dashboard icon collection",
		"Apps dashboard payload publication", "Apps dashboard disk cache save",
	}) do
		helpers.it("names the refused " .. step, function() refuse_after_open(nth, step) end)
	end

	helpers.it("names a refused readiness retry", function()
		refuse_after_open(5, "Apps dashboard bootstrap retry", { page = function() return "undefined" end })
	end)

	helpers.it("names a refused live refresh", function()
		Desk.open(function(dashboard, desk)
			desk.on_after = function() return nil, false end
			helpers.assert_eq(dashboard.push_live_update(), false)
			helpers.assert_true(Desk.logged(desk, "error", "Apps dashboard live refresh timer was not committed"))
		end)
	end)

	helpers.it("ignores a timer that fires while it is still being acquired", function()
		Desk.open(function(dashboard, desk)
			desk.on_after = function(entry)
				entry.fn()
				return nil, false
			end
			helpers.assert_eq(dashboard.push_live_update(), false)
			helpers.assert_eq(#desk.evaluations, 0)
		end)
	end)

	helpers.it("ignores a message posted while the window is being built", function()
		Desk.load(function(dashboard, desk)
			desk.during_create = function() desk.send({ action = "pick" }) end
			helpers.assert_eq(dashboard.show(), true)
			desk.settle()
			helpers.assert_nil(desk.discovery)
		end)
	end)

	helpers.it("leaves a successor open when a retired window's step is refused", function()
		Desk.open(function(dashboard, desk)
			desk.on_after = function()
				desk.on_after = nil
				dashboard.close()
				dashboard.show()
				return nil, false
			end
			desk.turn()
			helpers.assert_eq(#desk.views, 2)
			helpers.assert_true(dashboard.window() == desk.views[2])
			helpers.assert_eq(desk.views[2].deleted, 0)
			desk.settle()
			helpers.assert_true(#Desk.publications(desk) > 0, "the successor still fills itself")
		end)
	end)
end)

helpers.describe("apps dashboard window: a page that fails", function()
	--- Opens a page whose scripts fail in one way, refreshes twice and returns the errors.
	local function errors_with(evaluate, spec)
		local errors
		Desk.open(function(dashboard, desk)
			desk.evaluate = evaluate
			if spec then desk.on_log = spec end
			desk.settle()
			dashboard.push_live_update()
			desk.settle()
			errors = desk.logs.error
		end)
		return errors
	end

	for category, evaluate in pairs({
		["submission refused"] = function() return nil end,
		["submission raised"] = function() error("native") end,
		["execution failed"] = function(view, _, done) done(nil, { code = 4 }); return view end,
	}) do
		helpers.it("reports a " .. category .. " once per window", function()
			local errors = errors_with(evaluate)
			helpers.assert_eq(errors, { "Apps dashboard JavaScript " .. category
				.. " (manifest readiness, generation=1); repeats suppressed." })
		end)
	end

	for label, failing in pairs({
		["an invalid applied state"] = { result = "yes", category = "publication result invalid" },
		["a failing completion"] = { result = true, category = "completion failed" },
	}) do
		helpers.it("reports " .. label .. " on the publication itself", function()
			local errors = errors_with(function(view, code, done)
				done(code:sub(1, 7) == "typeof " and "function" or failing.result)
				return view
			end, failing.category == "completion failed" and function(level)
				if level == "success" then error("sink") end
			end or nil)
			helpers.assert_eq(errors, { "Apps dashboard JavaScript " .. failing.category
				.. " (manifest publication, generation=1); repeats suppressed." })
		end)
	end

	helpers.it("ignores an answer the page gives before refusing the script", function()
		local submitted = 0
		errors_with(function(_, _, done)
			submitted = submitted + 1
			done("function")
			return nil
		end)
		helpers.assert_eq(submitted, 2, "no publication follows a refused readiness probe")
	end)
end)
