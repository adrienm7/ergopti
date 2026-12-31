--- tests/unit/diagnostics/ui/test_action_picker_pool_observer_refusals.lua

--- ==============================================================================
--- MODULE: Action Picker Pool Observer Refusal Reasons
--- DESCRIPTION:
--- The action picker proof reads a live window on a real Mac and posts through
--- it. A wrong owner, session, native object, argument or completion must be
--- refused with the reason the supervisor records. The userdata are closed Lua
--- files standing for native objects; nothing here is native evidence.
--- ==============================================================================

local helpers = require("tests.helpers")
local driver = helpers.driver_root():gsub("[/\\]$", "")
local ids = require("core.text._generated.repo_paths").ids
local repo = driver:sub(1, #driver - #ids["ergoptia.macos"] - 1)
local Observer = assert(dofile(repo .. "/" .. ids.tools .. "/diagnostics/macos/windows/macos_action_picker_pool_observer.lua"))

local MODULES = { "core.text.engine.json", "core.ui.adapters.webview_result", "core.lifecycle.engine.compat.utf8" }

--- A closed file used as a userdata with a chosen metatable, or none.
local function userdata_value(metatable)
	local value = assert(io.tmpfile()); assert(value:close())
	if metatable == false then metatable = nil else metatable = metatable or {} end
	debug.setmetatable(value, metatable)
	return value
end

--- A picker whose session is its second upvalue, as in a module with other state.
local function picker_over(session)
	local _other, _active_session = 1, session
	return { open = function() return _other, _active_session end }
end

local function live_session()
	return { webview = userdata_value(), usercontent = userdata_value() }
end

local function source_of(picker) return debug.getinfo(picker.open, "S").source end

--- Requires a refusal that names the expected reason.
local function refuses(callback, reason)
	local accepted, detail = pcall(callback)
	helpers.assert_eq(accepted, false, "expected a refusal: " .. reason)
	helpers.assert_true(tostring(detail):find(reason, 1, true) ~= nil,
		"refusal must say '" .. reason .. "', said " .. tostring(detail))
end

local function snapshot_refuses(session, reason)
	local picker = picker_over(session)
	refuses(function() Observer.snapshot(picker, source_of(picker)) end, reason)
end

helpers.describe("action picker pool observer snapshot refusals", function()
	helpers.it("finds the session behind the module's other state", function()
		local session = live_session()
		local picker = picker_over(session)
		local seen = Observer.snapshot(picker, source_of(picker))
		helpers.assert_true(rawequal(seen.view, session.webview))
		helpers.assert_true(rawequal(seen.controller, session.usercontent))
	end)

	helpers.it("refuses a picker that is not the module table", function()
		local picker = picker_over(live_session())
		local source = source_of(picker)
		refuses(function() Observer.snapshot(userdata_value({ __index = picker }), source) end, "assert")
	end)

	helpers.it("names each refused owner", function()
		local picker = picker_over(live_session())
		refuses(function() Observer.snapshot(picker, "@other") end, "foreign ActionPicker owner")
		snapshot_refuses(nil, "exact source-pinned current session is unavailable")
		local closing = live_session(); closing.closing = true
		snapshot_refuses(closing, "current session is revoked")
		snapshot_refuses({ usercontent = userdata_value() }, "actual native view is unavailable")
		snapshot_refuses({ webview = userdata_value() }, "actual native UCC is unavailable")
	end)

	helpers.it("refuses a controller that is not a live native object", function()
		for _, controller in ipairs({ userdata_value(false), setmetatable({}, {}) }) do
			local session = live_session(); session.usercontent = controller
			snapshot_refuses(session, "actual native UCC is unavailable")
		end
	end)
end)

--- A completion port recording what the observer evaluates.
local function port()
	local seen = { scripts = {} }
	seen.view = userdata_value({ __index = { evaluateJavaScript = function(_, script, completion)
		seen.scripts[#seen.scripts + 1], seen.completion = script, completion
	end } })
	return seen
end

--- Posts through the observer and returns what the supervisor receives.
local function completed_with(value, failure)
	local outcome = {}
	local native = port()
	Observer.post_registered_action({ view = native.view }, "owned_id", function(accepted, detail)
		outcome.accepted, outcome.detail = accepted, detail
	end)
	native.completion(value, failure)
	return outcome
end

helpers.describe("action picker pool observer post refusals", function()
	helpers.it("evaluates nothing for an argument it cannot post", function()
		helpers.with_stub_scope(MODULES, function()
			for _, case in ipairs({ { "" }, { 7 }, { {} }, { "owned_id", "not a function" }, { "owned_id", false } }) do
				local native = port()
				local completed = case[2]
				if completed == nil then completed = function() end end
				refuses(function()
					Observer.post_registered_action({ view = native.view }, case[1], completed)
				end, "assert")
				helpers.assert_eq(#native.scripts, 0)
			end
		end)
	end)

	helpers.it("refuses to post into a consumed view", function()
		helpers.with_stub_scope(MODULES, function()
			local native = port()
			debug.setmetatable(native.view, nil)
			refuses(function()
				Observer.post_registered_action({ view = native.view }, "owned_id", function() end)
			end, "B was consumed before its real frontend post")
			helpers.assert_eq(#native.scripts, 0)
		end)
	end)

	helpers.it("tells the supervisor why a completion was not accepted", function()
		helpers.with_stub_scope(MODULES, function()
			local failed = completed_with(true, { code = 5, domain = "WKErrorDomain" })
			helpers.assert_eq(failed.accepted, false)
			helpers.assert_true(failed.detail:find("native frontend evaluation failed", 1, true) ~= nil)
			for _, value in ipairs({ false, 1, "true" }) do
				local outcome = completed_with(value, nil)
				helpers.assert_eq(outcome.accepted, false)
				helpers.assert_true(outcome.detail:find("native frontend completion was not primitive true", 1, true)
					~= nil)
			end
			helpers.assert_eq(completed_with(true, nil).accepted, true)
		end)
	end)
end)
