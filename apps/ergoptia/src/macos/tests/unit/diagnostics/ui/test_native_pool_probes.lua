--- tests/unit/diagnostics/ui/test_native_pool_probes.lua

--- ==============================================================================
--- MODULE: Native Pool Probe Refusal Controls
--- DESCRIPTION:
--- Runs the three WebView pool probes whole against controlled ports. Each must
--- publish one "ok" receipt only when both windows were opened, driven, closed
--- and collected, and an "error" naming the reason for every other answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.native_pool_world")

local TITLES = { layout = "LayoutManager", permission = "PermissionDialog", picker = "ActionPicker" }

local function outcome(kind, faults)
	local world = World.start(kind, faults)
	World.drain(world)
	return world.receipt, world
end

local function said(receipt) return table.concat(receipt.errors, "\n") end

--- Requires an error receipt naming the reason.
local function refused(kind, reason, faults)
	local receipt, world = outcome(kind, faults)
	helpers.assert_not_nil(receipt, "no receipt for " .. reason)
	helpers.assert_eq(receipt.status, "error", "reported as success: " .. reason)
	helpers.assert_true(said(receipt):find(reason, 1, true) ~= nil, "expected " .. reason .. ", said " .. said(receipt))
	return receipt, world
end

--- Answers only for one of the two windows.
local function on(phase, value) return function(_, session) if session.phase == phase then return value end end end

local COMMON = {
	schema_version = 1, nonce = "nonce-1", source_revision = "rev-1", source_manifest_digest = "digest-1",
	pid = 4242, version = "1.2.3", arch = "arm64", status = "ok", native_apis_unmodified = true,
	observation = "private source-pinned observer; read-only Lua upvalue inspection",
	native_input = "not attempted; no physical input, synthetic key or AppleEvent",
	ucc_userdata_gc = "unmeasured; actual controller deliberately retained",
	a_retired_before_b_open = true, same_ucc_exact = true, distinct_views = true,
	product_timer_baseline = 0, product_timer_final = 0,
}
local OWN = {
	layout = { contract = "native.layout-manager-controller-pool",
		native_identity = "private read-only dispatch stack; raw native name and exact webView observed",
		weak_scope = "per-window lease receiver and domain; pooled dispatcher retained",
		business_scope = "registry snapshot and refresh controlled; no TIS, install, select or network",
		business_ports_restored = true, a_refresh_count_unchanged = true },
	permission = { contract = "native.permission-dialog-controller-pool",
		native_identity = "private read-only dispatch stack; raw native name and exact webView observed",
		weak_scope = "per-window lease receiver, settings callback and sentinel; pooled dispatcher retained",
		business_scope = "open_settings callback recorded; no System Settings opened or permission granted",
		settings_callbacks_collected = true, a_settings_count_unchanged = true },
	picker = { contract = "native.action-picker-controller-pool",
		business_scope = "program and automation discovery controlled; no user assignment executed",
		business_ports_restored = true, a_confirmation_count_unchanged = true },
}
local WINDOW = {
	layout = { visible_before = true, native_policy_observed = true, retained_before = true, business_refreshes = 2,
		javascript_completed = true, ax_close_ack = true, userdata_consumed = true, receiver_collected = true,
		domain_collected = true, product_timer_retired = true },
	permission = { visible_before = true, native_policy_observed = true, retained_before = true,
		business_settings = 1, javascript_completed = true, ax_close_ack = true, userdata_consumed = true,
		receiver_collected = true, callback_collected = true, sentinel_collected = true, owner_closed_once = true,
		product_timer_retired = true },
	picker = { visible_before = true, native_policy_observed = true, retained_before = true,
		business_confirmations = 1, expected_id_received = true, javascript_completed = true, ax_close_ack = true,
		userdata_consumed = true, callback_collected = true, sentinel_collected = true,
		product_timer_retired = true },
}

local LOADED = { layout = "LayoutManager already loaded", permission = "PermissionDialog already loaded",
	picker = "ActionPicker was already loaded" }

local function reasons(kind)
	local foreign = "foreign production owner"
	return {
		["an already loaded host"] = LOADED[kind], ["an already loaded pool"] = "ControllerPool was already loaded",
		["a substituted WebView module"] = "identity differs", ["no GUI screen"] = "native GUI unavailable",
		["a Lua WebView constructor"] = "WebView constructor is not native",
		["a Lua controller constructor"] = "UCC constructor is not native", ["a foreign host owner"] = foreign,
		["a foreign pool owner"] = foreign, ["a foreign builder owner"] = foreign,
		["a foreign scheduler owner"] = foreign,
	}
end

local function expected(kind)
	local receipt = { errors = {} }
	for key, value in pairs(COMMON) do receipt[key] = value end
	for key, value in pairs(OWN[kind]) do receipt[key] = value end
	for index, phase in ipairs({ "a", "b" }) do
		local window = { window_id = 100 + index, host_pid = 4242 }
		for key, value in pairs(WINDOW[kind]) do window[key] = value end
		if kind ~= "picker" then window.native_message = { name = "bridge-of-" .. phase, webview_exact = true } end
		receipt[phase] = window
	end
	return receipt
end

for _, kind in ipairs({ "layout", "permission", "picker" }) do
	helpers.describe(kind .. " pool probe healthy run", function()
		helpers.it("publishes one exact receipt and leaves no timer behind", function()
			local receipt, world = outcome(kind)
			helpers.assert_eq(receipt, expected(kind))
			helpers.assert_eq(#world.sessions, 2)
			for _, entry in ipairs(world.queue) do helpers.assert_true(entry.stopped == true) end
			helpers.assert_eq(next(world.state.timers), nil)
			helpers.assert_true(world.state.finished)
			helpers.assert_eq(#world.state.errors, 0)
			helpers.assert_true(world.delays[35] and world.delays[0.05])
			helpers.assert_eq(world.privacy[1], "redaction policy")
			helpers.assert_eq(world.translated, true)
			local root = World.ROOT
			helpers.assert_eq(world.env.package.path, root .. "/macos/?.lua;" .. root .. "/macos/?/init.lua;"
				.. root .. "/_shared/?.lua;" .. root .. "/_shared/?/init.lua;kept")
			helpers.assert_true(world.policy_path:find(root .. "/_shared/", 1, true) == 1)
		end)

		helpers.it("records each completion it observed", function()
			local _, world = outcome(kind)
			local seen = {}
			for _, entry in ipairs(world.evaluations) do
				seen[#seen + 1] = entry.phase .. ":" .. entry.kind .. ":" .. tostring(entry.result)
				if entry.kind ~= "confirm" then
					helpers.assert_eq(entry.value_type, "table")
					helpers.assert_eq(entry.metatable_type, "nil")
					helpers.assert_eq(entry.result_type, "boolean")
					helpers.assert_eq(entry.value.code, 0)
				end
			end
			local steps = { layout = { "refresh" }, permission = { "ready", "settings" }, picker = { "ready", "confirm" } }
			local wanted = {}
			for _, phase in ipairs({ "a", "b" }) do
				for _, step in ipairs(steps[kind]) do wanted[#wanted + 1] = phase .. ":" .. step .. ":true" end
			end
			helpers.assert_eq(seen, wanted)
		end)

		helpers.it("waits for late page answers before judging", function()
			for _, step in ipairs({ "ready", "click", "post" }) do
				local receipt = outcome(kind, { delay = function(_, asked) if asked == step then return 1 end end })
				helpers.assert_eq(receipt.status, "ok", step)
				helpers.assert_eq(receipt, expected(kind))
			end
		end)
	end)

	helpers.describe(kind .. " pool probe refuses to start", function()
		local host = World.KINDS[kind].host
		local REASONS = reasons(kind)
		if kind ~= "picker" then REASONS["an already loaded pool"] = "ControllerPool already loaded" end
		local function loaded(name)
			return { prepare = function(world) world.env.package.loaded[name] = {} end }
		end
		local cases = {
			["a configuration that is no table"] = { config = function() return "config" end },
			["a completion that is no function"] = { done = function() return "done" end },
			["no production root"] = { config = function(_, c) c.production_root = nil end },
			["another runtime version"] = { config = function(_, c) c.expected_version = "9" end },
			["a nonce that is no text"] = { config = function(_, c) c.nonce = 7 end },
			["an already loaded host"] = loaded(host),
			["an already loaded pool"] = loaded("core.ui.ui.webview_controller_pool"),
			["a substituted WebView module"] = { webview_module = function() return {} end },
			["no GUI screen"] = { screen = function() return true end },
			["a Lua WebView constructor"] = { prepare = function(w) w.env.hs.webview.new = function() end end },
			["a Lua controller constructor"] = { prepare = function(w)
				w.env.hs.webview.usercontent.new = function() end end },
			["no WebView metatable"] = { metatable = function(_, name) return name == "hs.webview" end },
			["no controller metatable"] = { metatable = function(_, name) return name ~= "hs.webview" end },
			["no controller callback method"] = { prepare = function(w) w.controller_methods.setCallback = nil end },
			["no window close method"] = { prepare = function(w) w.view_methods.hswindow = nil end },
			["a foreign host owner"] = { source = function(_, name) if name == "host" then return "/foreign.lua" end end },
			["a foreign pool owner"] = { source = function(_, name) if name == "pool" then return "/foreign.lua" end end },
			["a foreign builder owner"] = { source = function(_, n) if n == "builder" then return "/foreign.lua" end end },
			["a foreign scheduler owner"] = { source = function(_, n) if n == "scheduler" then return "/x.lua" end end },
			["an unreadable privacy policy"] = { policy_open = function() return true end },
			["a short privacy policy"] = { policy_read = function() return true end },
			["a privacy policy that cannot close"] = { policy_close = function() return true end },
		}
		for label, faults in pairs(cases) do
			helpers.it(label, function()
				local world
				faults = setmetatable({ required = function(owner) world = owner end }, { __index = faults })
				local ok, detail = pcall(function()
					world = World.start(kind, faults)
				end)
				helpers.assert_eq(ok, false, "the probe started despite " .. label)
				helpers.assert_true(tostring(detail):find(REASONS[label] or "", 1, true) ~= nil, tostring(detail))
			end)
		end
	end)

	helpers.describe(kind .. " pool probe refuses a wrong window", function()
		local cases = {
			{ "native window identity unavailable", { window_pid = on("a", 1) } },
			{ "native window identity unavailable", { window_id = on("a", "101") } },
			{ "native window identity unavailable", { window_id = on("b", 0) } },
			{ "native", { delete_on_close = on("a", true) } },
			{ "native", { new_windows = on("b", true) } },
			{ "policy differs", { new_windows = on("a", true) } },
			{ "actual AX close refused", { close = function() return false end } },
			{ "actual AX close refused", { close = function() return 1 end } },
			{ TITLES[kind] .. " native deadline exceeded", { hidden = function() return true end } },
			{ TITLES[kind] .. " native deadline exceeded", { retire = function() return true end } },
			{ TITLES[kind] .. " native deadline exceeded", { retired = function(world) world.product_timers = 1 end } },
			{ TITLES[kind] .. (kind == "layout" and " open" or kind == "picker" and " open" or " show") .. " refused",
				{ open = function() return false end } },
			{ "refused", { open = function() return 1 end } },
		}
		for index, case in ipairs(cases) do
			helpers.it(index .. " " .. case[1], function()
				local receipt = refused(kind, case[1], case[2])
				helpers.assert_eq(receipt.a_confirmation_count_unchanged, nil)
				helpers.assert_eq(receipt.a_refresh_count_unchanged, nil)
				helpers.assert_eq(receipt.a_settings_count_unchanged, nil)
			end)
		end

		helpers.it("gives up 35 s after it started, not before and not much later", function()
			local _, world = refused(kind, "native deadline exceeded", { hidden = function() return true end })
			helpers.assert_true(world.clock >= 35 and world.clock < 36, tostring(world.clock))
			local slow = { delay = function() return 34 end, hidden = function(w)
				if w.clock < 30 then return true end end }
			helpers.assert_eq((outcome(kind, slow)).status, "error")
			local late = outcome(kind, { hidden = function(w) if w.clock < 30 then return true end end })
			helpers.assert_eq(late.status, "ok")
		end)

		helpers.it("refuses a second window that reuses the first view", function()
			local first
			refused(kind, "B reused consumed", { view = function(world, number)
				if number == 1 then first = world.env.hs.webview.new(); return first end
				debug.setmetatable(first, { __index = world.view_methods })
				return first
			end })
		end)

		helpers.it("refuses a second window on another controller", function()
			refused(kind, "did not reuse its exact", { controller = function(world, session)
				if session.phase == "b" then return world.env.hs.webview.usercontent.new() end
			end })
		end)

	end)

	helpers.describe(kind .. " pool probe refuses a tampered native surface", function()
		helpers.it("reports a timer that would not stop", function()
			for _, answer in ipairs({ false, {} }) do
				refused(kind, "probe timer stop refused", { stop = function() return answer end })
			end
			refused(kind, "probe timer stop refused", { stop = function() error("native stop raised") end })
		end)

		helpers.it("reports replaced native methods without restoring them itself", function()
			local replaced = { "windowCallback", "delete", "evaluateJavaScript", "hswindow", "deleteOnClose" }
			if kind == "permission" then replaced[#replaced + 1] = "allowNewWindows" end
			for _, name in ipairs(replaced) do
				local receipt = outcome(kind, { retired = function(world)
					if world.replaced then return end
					world.replaced = true
					local inner = world.view_methods[name]
					world.view_methods[name] = function(...) return inner(...) end
				end })
				helpers.assert_eq(receipt.native_apis_unmodified, false, name)
			end
			for _, change in ipairs({
				function(w) w.env.hs.webview.new = function() return w.saved_new() end end,
				function(w) w.env.hs.webview.usercontent.new = function() end end,
				function(w) w.controller_methods.setCallback = function() end end,
			}) do
				local receipt = outcome(kind, { retired = function(world)
					world.saved_new = world.saved_new or world.env.hs.webview.new
					if world.replaced then return end
					world.replaced = true
					change(world)
				end })
				helpers.assert_eq(receipt.native_apis_unmodified, false)
			end
		end)
	end)
end

helpers.describe("pool probe page evaluation", function()
	for _, kind in ipairs({ "layout", "permission" }) do
		local step = kind == "layout" and "native refresh completion refused" or "native settings evaluation refused"
		helpers.it(kind .. " refuses a failed or untrue click", function()
			for _, reply in ipairs({ { value = false }, { value = 1 }, { value = true, failure = { code = 4 } } }) do
				refused(kind, step, { evaluation = function(_, asked) if asked == "click" then return reply end end })
			end
		end)

		helpers.it(kind .. " refuses a click that never completes", function()
			refused(kind, "native deadline exceeded", { evaluation = function(_, asked)
				if asked == "click" then return { silent = true } end end })
		end)
	end

	for _, case in ipairs({ { "permission", "native readiness refused" },
		{ "picker", "frontend readiness evaluation failed" } }) do
		local kind = case[1]
		helpers.it(kind .. " refuses a failed or non boolean readiness", function()
			for _, reply in ipairs({ { value = 1 }, { value = true, failure = { code = 4 } } }) do
				refused(kind, case[2], { evaluation = function(_, asked) if asked == "ready" then return reply end end })
			end
		end)

		helpers.it(kind .. " asks again until the page is ready", function()
			local asked = 0
			local receipt, world = outcome(kind, { evaluation = function(_, step)
				if step ~= "ready" then return end
				asked = asked + 1
				if asked < 3 then return { value = false } end
			end })
			helpers.assert_eq(receipt.status, "ok")
			helpers.assert_eq(asked, 4)
			helpers.assert_eq(world.evaluations[1].result, false)
		end)
	end
end)
