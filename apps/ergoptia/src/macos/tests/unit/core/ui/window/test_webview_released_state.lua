--- tests/unit/core/ui/window/test_webview_released_state.lua

--- ==============================================================================
--- MODULE: Webview Released State
--- DESCRIPTION:
--- Proves that a closed window and a released bridge lease leave nothing behind:
--- no native call on a deleted window, no controller that was never made, and no
--- token kept alive.
---
--- WHY:
--- Every window open retries what the closed ones still owe. A window kept there
--- after its deletion is called again at each open, on a freed native object.
--- ==============================================================================

local helpers = require("tests.helpers")
local CloseOwner = require("core.ui.ui.webview_close_owner")
local Pool = require("core.ui.ui.webview_controller_pool")

local LOGGER = { error = function() end }

--- A pool whose native constructor answers what the case returns.
local function new_pool(make)
	return Pool.new(function()
		local controller = make()
		if controller then controller.setCallback = function(self) return self end end
		return controller
	end, LOGGER)
end

helpers.describe("webview close owner: after the deletion", function()
	helpers.it("calls a deleted window no more", function()
		local calls, deferred = 0, nil
		local owner = CloseOwner.new({ after = function(_, work) deferred = work; return true end }, LOGGER)
		local view, notify = {}, nil
		local methods = {
			deleteOnClose = function(self, state) calls = calls + 1; if state == nil then return false end; return self end,
			windowCallback = function(self, work) notify = work; return self end,
			delete = function(self) calls = calls + 1; setmetatable(self, nil) end,
		}
		setmetatable(view, { __index = methods })
		helpers.assert_eq(owner.bind(view), true)
		notify("closing")
		deferred()
		-- What a freed native object still answers would hide the call.
		for name, method in pairs(methods) do view[name] = method end
		local settled = calls
		helpers.assert_eq({ owner.retry_cleanup(), calls }, { true, settled })
	end)
end)

helpers.describe("webview close owner: a window that deleted itself", function()
	--- A bound window whose close is notified, with its calls counted.
	local function closed()
		local f = { calls = 0, view = {} }
		local owner = CloseOwner.new({ after = function(_, work) f.deferred = work; return true end }, LOGGER)
		local function count(self) f.calls = f.calls + 1; return self end
		setmetatable(f.view, { __index = { delete = count,
			deleteOnClose = function(self, state) if state == nil then return false end; return self end,
			windowCallback = function(self, work) f.notify = work; return self end } })
		owner.bind(f.view)
		f.notify("closing")
		setmetatable(f.view, nil)
		f.view.delete, f.view.deleteOnClose = count, count
		f.owner = owner
		return f
	end

	helpers.it("is not called again by its deferred cleanup", function()
		local f = closed()
		f.deferred()
		helpers.assert_eq(f.calls, 0)
	end)

	helpers.it("is not kept once its cleanup is settled", function()
		local f = closed()
		f.deferred()
		local kept = setmetatable({ f.view }, { __mode = "v" })
		f.view, f.notify, f.deferred = nil, nil, nil
		collectgarbage()
		helpers.assert_eq(kept[1], nil)
		helpers.assert_eq(f.owner.retry_cleanup(), true)
	end)
end)

helpers.describe("webview controller pool: after a refusal or a release", function()
	helpers.it("gives the next window a controller of its own, not the one that was never made", function()
		local answer = nil
		local pool = new_pool(function() return answer end)
		helpers.assert_nil((pool.reserve("action_picker")))
		answer = {}
		local token, controller = pool.reserve("action_picker")
		helpers.assert_type(token, "table")
		helpers.assert_true(rawequal(controller, answer))
	end)

	helpers.it("hands out a token whose metatable is sealed, and frees it once released", function()
		local pool = new_pool(function() return {} end)
		local alive = setmetatable({}, { __mode = "k" })
		local kept = pool.reserve("action_picker")
		do
			local token = pool.reserve("action_picker")
			helpers.assert_eq(getmetatable(token), false)
			alive[token] = true
			helpers.assert_eq(pool.release(token), true)
		end
		collectgarbage()
		collectgarbage()
		helpers.assert_nil(next(alive))
		helpers.assert_eq(pool.release(kept), true)
	end)
end)

return true
