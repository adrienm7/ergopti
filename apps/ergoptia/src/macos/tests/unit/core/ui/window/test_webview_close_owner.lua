--- tests/unit/core/ui/window/test_webview_close_owner.lua

--- ==============================================================================
--- MODULE: Deferred Native Close Ownership
--- DESCRIPTION:
--- A closed window's webview is deleted after Cocoa's close notification, never
--- inside it, and stays owned until the native side consumed it. Driven through a
--- webview double with the real contract: delete() consumes the userdata, which
--- then has no metatable. Every refusal is followed by the retry that settles it,
--- so a leaked window cannot pass for a closed one.
--- ==============================================================================

local helpers = require("tests.helpers")
local CloseOwner = require("core.ui.ui.webview_close_owner")

--- One owner over recorded ports.
--- @param after function|nil Replaces the accepting DeferredWork.after.
--- @return table owner, table record
local function new_owner(after)
	local record = { timers = {}, errors = {} }
	local owner = CloseOwner.new({ after = function(seconds, work, label)
		record.timers[#record.timers + 1] = { seconds = seconds, work = work, label = label }
		if after then return after(work, record) end
		return true
	end }, { error = function(log, format, ...)
		record.errors[#record.errors + 1] = { log, string.format(format, ...):match("^[^\n]+") }
	end })
	return owner, record
end

--- A webview double: deletion consumes it, as the native userdata's does.
--- @param refuse table|nil { delete?, setter?, getter?, callback? } functions replacing an answer.
local function webview(refuse)
	local view = { calls = {}, delete_on_close = true }
	local ports = refuse or {}
	local methods = {}
	function methods.deleteOnClose(self, state)
		if state == nil then
			self.calls[#self.calls + 1] = "read policy"
			if ports.getter then return ports.getter() end
			return self.delete_on_close
		end
		self.calls[#self.calls + 1] = "policy " .. tostring(state)
		if ports.setter then return ports.setter() end
		self.delete_on_close = state
		return self
	end
	function methods.windowCallback(self, work)
		self.calls[#self.calls + 1] = "callback"
		self.notify = work
		if ports.callback then return ports.callback() end
		return self
	end
	function methods.delete(self)
		self.calls[#self.calls + 1] = "delete"
		if ports.delete then return ports.delete(self) end
		setmetatable(self, nil)
	end
	view.ports = ports
	return setmetatable(view, { __index = methods })
end

local BOUND = { "policy false", "read policy", "callback" }
local DELETED = { "policy false", "read policy", "callback", "policy false", "read policy", "delete" }
local OWNED = "Closed WebView cleanup remains owned: "
local REFUSED = "Closed WebView deferred cleanup refused; exact owner retained: "

helpers.describe("webview close owner binding", function()
	helpers.it("disarms the recursive native policy, then binds, and closes nothing", function()
		local owner, record = new_owner()
		local view = webview()
		helpers.assert_eq(owner.bind(view), true)
		helpers.assert_eq(view.calls, BOUND)
		helpers.assert_eq(#record.timers, 0)
		helpers.assert_eq(owner.retry_cleanup(), true)
		helpers.assert_eq(view.calls, BOUND, "an open window is not cleaned up")
	end)

	helpers.it("raises on each step the native side did not acknowledge", function()
		local cases = {
			{ { setter = function() return nil end }, "native close policy was not acknowledged" },
			{ { getter = function() return true end }, "native recursive close policy remains enabled" },
			{ { getter = function() return nil end }, "native recursive close policy remains enabled" },
			{ { callback = function() return nil end }, "native close callback was not acknowledged" },
		}
		for _, case in ipairs(cases) do
			local owner = new_owner()
			local ok, err = pcall(owner.bind, webview(case[1]))
			helpers.assert_eq(ok, false)
			helpers.assert_eq((tostring(err):gsub("^.-:%d+: ", "")), case[2])
		end
		local owner = new_owner()
		helpers.assert_eq(pcall(owner.disarm, webview(cases[1][1])), false, "the factory uses the same check")
	end)
end)

helpers.describe("webview close owner cleanup", function()
	helpers.it("deletes the window once, one run-loop turn after its close, for either close event", function()
		for _, action in ipairs({ "closing", "closed" }) do
			local owner, record = new_owner()
			local view, heard = webview(), 0
			owner.bind(view, function() heard = heard + 1 end)
			for _, other in ipairs({ "focusChange", "frameChange" }) do view.notify(other) end
			helpers.assert_eq({ heard, #record.timers }, { 0, 0 }, "other window events close nothing")
			view.notify(action)
			helpers.assert_eq({ heard, #record.timers }, { 1, 1 })
			view.notify("closing")
			view.notify("closed")
			helpers.assert_eq({ heard, #record.timers }, { 1, 1 })
			helpers.assert_eq({ record.timers[1].seconds, record.timers[1].label }, { 0, "ui_builder.closed_webview" })
			helpers.assert_eq(view.calls, BOUND, "nothing is deleted inside the notification")
			helpers.assert_eq(owner.retry_cleanup(), true, "a scheduled cleanup does not hold back a new window")
			helpers.assert_eq(view.calls, BOUND, "and is left to its own timer")
			record.timers[1].work()
			helpers.assert_eq(view.calls, DELETED)
			record.timers[1].work()
			helpers.assert_eq(owner.retry_cleanup(), true)
			helpers.assert_eq(view.calls, DELETED)
			helpers.assert_eq(record.errors, {})
		end
	end)

	helpers.it("closes without an observer, and reports one that raises", function()
		local owner, record = new_owner()
		local silent, failing = webview(), webview()
		owner.bind(silent, "no function")
		owner.bind(failing, function() error("observer", 0) end)
		silent.notify("closed")
		helpers.assert_eq(record.errors, {})
		failing.notify("closed")
		helpers.assert_eq(record.errors, { { "ui_builder", "WebView close callback failed: observer" } })
		record.timers[1].work()
		record.timers[2].work()
		helpers.assert_eq({ getmetatable(silent), getmetatable(failing) }, { nil, nil }, "both are deleted")
		helpers.assert_eq(#record.errors, 1)
	end)
end)

helpers.describe("webview close owner debts", function()
	helpers.it("accepts a window its observer already deleted", function()
		local owner, record = new_owner()
		local view = webview()
		owner.bind(view, function() view:delete() end)
		view.notify("closed")
		local calls = #view.calls
		record.timers[1].work()
		helpers.assert_eq(#view.calls, calls, "the consumed window is never called again")
		helpers.assert_eq(record.errors, {})
	end)

	helpers.it("retains a window whose deletion did not consume it, until a retry does", function()
		local cases = {
			{ { delete = function() end }, "userdata not consumed." },
			{ { delete = function() return false end }, "userdata not consumed." },
			{ { delete = function() error("native refusal", 0) end }, "native refusal" },
		}
		for _, case in ipairs(cases) do
			local owner, record = new_owner()
			local view = webview(case[1])
			owner.bind(view)
			view.notify("closed")
			record.timers[1].work()
			helpers.assert_eq(record.errors, { { "ui_builder", OWNED .. case[2] } })
			helpers.assert_eq(owner.retry_cleanup(), false)
			helpers.assert_eq(#record.errors, 2)
			view.ports.delete = nil
			helpers.assert_eq(owner.retry_cleanup(), true)
			helpers.assert_eq(getmetatable(view), nil)
			local calls = #view.calls
			helpers.assert_eq(owner.retry_cleanup(), true)
			helpers.assert_eq(#view.calls, calls, "the debt is gone")
			helpers.assert_eq(#record.errors, 2)
		end
	end)

	helpers.it("deletes nothing whose recursive policy came back", function()
		local owner, record = new_owner()
		local view = webview()
		owner.bind(view)
		view.notify("closed")
		view.ports.getter = function() return true end
		record.timers[1].work()
		helpers.assert_eq(view.calls[#view.calls], "read policy", "delete() is never reached")
		helpers.assert_eq(#record.errors, 1)
	end)
end)

helpers.describe("webview close owner debts of several windows", function()
	helpers.it("answers for every window: one retained debt holds back the next, whatever the others", function()
		local owner, record = new_owner(function() return false end)
		local stuck = webview({ delete = function() end })
		local views = { webview(), stuck, webview() }
		for _, view in ipairs(views) do owner.bind(view); view.notify("closed") end
		helpers.assert_eq(#record.errors, 3)
		helpers.assert_eq(owner.retry_cleanup(), false)
		helpers.assert_eq({ getmetatable(views[1]), getmetatable(views[3]) }, { nil, nil })
		stuck.ports.delete = nil
		helpers.assert_eq(owner.retry_cleanup(), true)
	end)

	helpers.it("is ready once every debt is settled, however each one was", function()
		local owner, record = new_owner(function() return false end)
		-- Each deletion settles the other window too, whichever comes first.
		local function delete(self) setmetatable(self, nil); owner.retry_cleanup() end
		local views = { webview({ delete = delete }), webview({ delete = delete }) }
		for _, view in ipairs(views) do owner.bind(view); view.notify("closed") end
		helpers.assert_eq(owner.retry_cleanup(), true)
		helpers.assert_eq({ views[1].calls, views[2].calls }, { DELETED, DELETED })
		local deleted_by_observer = webview()
		owner.bind(deleted_by_observer, function() deleted_by_observer:delete() end)
		deleted_by_observer.notify("closed")
		helpers.assert_eq(owner.retry_cleanup(), true)
		helpers.assert_eq(#record.errors, 3, "only the three refused timers are reported")
	end)

	helpers.it("accepts a window that consumes itself while it refuses", function()
		local owner, record = new_owner()
		local view = webview({ delete = function(self) setmetatable(self, nil); error("late", 0) end })
		owner.bind(view)
		view.notify("closed")
		record.timers[1].work()
		helpers.assert_eq(record.errors, {})
		helpers.assert_eq(owner.retry_cleanup(), true)
	end)

	helpers.it("treats a webview that never had a metatable as not consumed", function()
		local owner, record = new_owner()
		local view = webview()
		local plain = { deleteOnClose = getmetatable(view).__index.deleteOnClose,
			windowCallback = getmetatable(view).__index.windowCallback, calls = {},
			delete = function(self) self.calls[#self.calls + 1] = "delete" end }
		owner.bind(plain)
		plain.notify("closed")
		record.timers[1].work()
		helpers.assert_eq(plain.calls, DELETED)
		helpers.assert_eq(#record.errors, 1)
	end)
end)

helpers.describe("webview close owner scheduling refusals", function()
	helpers.it("keeps the window for a retry when no timer was committed", function()
		local cases = {
			{ function() return false end, REFUSED .. "false." },
			{ function() return "queued" end, REFUSED .. "queued." },
			{ function() error("no timer", 0) end, REFUSED .. "no timer" },
			{ function(work) work(); return true end, REFUSED .. "callback delivered before commit." },
		}
		for _, case in ipairs(cases) do
			local owner, record = new_owner(case[1])
			local view = webview()
			owner.bind(view)
			view.notify("closed")
			helpers.assert_eq(record.errors, { { "ui_builder", case[2] } })
			helpers.assert_eq(view.calls, BOUND, "nothing is deleted inside the notification")
			helpers.assert_eq(owner.retry_cleanup(), true)
			helpers.assert_eq(view.calls, DELETED)
		end
	end)

	helpers.it("never deletes inside another window's close notification", function()
		local owner, record = new_owner()
		local first, second = webview(), webview()
		local ready
		owner.bind(first)
		owner.bind(second, function()
			record.timers[1].work()
			ready = owner.retry_cleanup()
		end)
		first.notify("closed")
		second.notify("closed")
		helpers.assert_eq(first.calls, BOUND)
		helpers.assert_eq(ready, false, "a new window waits for that debt")
		helpers.assert_eq(record.errors, { { "ui_builder",
			"Closed WebView cleanup callback delivered inside a native close notification; exact owner retained." } })
		helpers.assert_eq(owner.retry_cleanup(), true)
		helpers.assert_eq(first.calls, DELETED)
		helpers.assert_eq(second.calls, BOUND, "the second one still has its own timer")
	end)

	helpers.it("stays inside the notification until the outermost observer returned", function()
		local owner, record = new_owner()
		local outer, inner = webview(), webview()
		owner.bind(inner)
		owner.bind(outer, function()
			inner.notify("closed")
			record.timers[2].work()
			helpers.assert_eq(inner.calls, BOUND, "the outer notification is still open")
		end)
		outer.notify("closed")
		helpers.assert_eq(#record.errors, 1)
		helpers.assert_eq(owner.retry_cleanup(), true)
		helpers.assert_eq(inner.calls, DELETED)
	end)
end)

helpers.describe("webview close owner re-entry and a failing logger", function()
	helpers.it("does not delete twice when the deletion re-enters the cleanup", function()
		local owner, record = new_owner()
		local answers = {}
		local view = webview({ delete = function(self)
			answers[#answers + 1] = owner.retry_cleanup()
			setmetatable(self, nil)
		end })
		owner.bind(view)
		view.notify("closed")
		record.timers[1].work()
		helpers.assert_eq(answers, { false })
		helpers.assert_eq(view.calls, DELETED)
		helpers.assert_eq(record.errors, {})
	end)

	helpers.it("keeps the cleanup going when the logger itself raises", function()
		local owner = CloseOwner.new({ after = function() return false end },
			{ error = function() error("log refused", 0) end })
		local view = webview({ delete = function() end })
		owner.bind(view, function() error("observer", 0) end)
		view.notify("closed")
		helpers.assert_eq(owner.retry_cleanup(), false)
		view.ports.delete = nil
		helpers.assert_eq(owner.retry_cleanup(), true)
	end)

	helpers.it("keeps the observer's window owned when a delivery inside it cannot be logged", function()
		local timers = {}
		local owner = CloseOwner.new({ after = function(_, work) timers[#timers + 1] = work; return true end },
			{ error = function() error("log refused", 0) end })
		local first, second, returned = webview(), webview(), nil
		owner.bind(first)
		owner.bind(second, function() returned = pcall(timers[1]) end)
		first.notify("closed")
		second.notify("closed")
		helpers.assert_eq(returned, true)
		helpers.assert_eq(owner.retry_cleanup(), true)
		helpers.assert_eq(first.calls, DELETED)
	end)
end)

return true
