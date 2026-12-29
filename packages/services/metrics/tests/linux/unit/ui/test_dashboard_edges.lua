--- tests/unit/metrics/ui/test_dashboard_edges.lua

--- ==============================================================================
--- MODULE: Statistics Pages Across Slow Writes (Linux)
--- DESCRIPTION:
--- A page that polls while a write is slow, the first page ever opened, a page
--- closed in the middle of a count, and what the log says of an incomplete
--- history: no request may pile up, answer the wrong page or stay unsaid.
--- ==============================================================================

local H = require("tests.helpers")
local logged = require("tests.support.logger_capture")

local Menu = require("tests.support.metrics.menu_world")

local TYPING = "metrics.ui.metrics_typing.bridge"

--- A keystats whose write is under way until `settle` runs.
local function owner(pending)
	local K, listeners = { pending = pending }, {}
	K.get_flush_status = function()
		return { phase = K.pending and "writing" or "idle", pending = K.pending, has_debt = K.pending,
			read_safe = not K.pending, committed = not K.pending, stopping = false, generation = 1 }
	end
	K.is_flush_pending = function() return K.pending end
	K.has_flush_debt = function() return K.pending end
	K.when_flush_settled = function(callback) listeners[#listeners + 1] = callback; return true end
	K.purge_generation = function() return 0 end
	K.settle = function()
		K.pending = false
		for _, callback in ipairs(listeners) do callback() end
	end
	return K
end

local function page(K)
	local state = { keystats = K, webview_manager = {
		page_current = function() return true end,
		eval_js = function() return true end,
	} }
	return state, { app_name = "metrics_typing", epoch = 1 }
end

H.describe("statistics pages during a slow write", function()
	local Flush = require("metrics.ui.flush_bridge")

	--- Queues requests of these kinds then a last poll; returns the names answered
	--- once the write settles, and whether a replaced poll stayed in memory.
	local function queued(order)
		local K = owner(true)
		local state, context = page(K)
		local answered, held = {}, setmetatable({}, { __mode = "k" })
		local controller = Flush.new("metrics_typing", function(result) answered[#answered + 1] = result.name end)
		local function ask(name, mutation)
			local function execute() return { name = name } end
			if name ~= "latest" and not mutation then held[execute] = true end
			H.assert_nil(controller.run(state, context, execute, mutation))
		end
		for index, kind in ipairs(order) do ask(kind .. index, kind == "write") end
		ask("latest", false)
		collectgarbage()
		collectgarbage()
		local kept = next(held) ~= nil
		K.settle()
		return answered, kept
	end

	H.it("let go of each poll a newer one replaced, and keep every change (flush-queue)", function()
		for _, case in ipairs({ { { "read", "write" }, { "write2", "latest" } },
			{ { "write", "read" }, { "write1", "latest" } },
			{ { "read", "write", "write" }, { "write2", "write3", "latest" } } }) do
			local answered, kept = queued(case[1])
			H.assert_eq(answered, case[2])
			H.assert_eq(kept, false, "a replaced poll is not kept for the length of the write")
		end
	end)

	H.it("let go of the page once the write is over or was never followed (flush-let-go)", function()
		for name, follows in pairs({ settled = true, refused = false }) do
			local K, kept = owner(true), nil
			-- The writer still holds its callback
			K.when_flush_settled = function(callback) kept = callback; return follows end
			local state, context = page(K)
			local answered, held = 0, setmetatable({}, { __mode = "k" })
			do
				local function execute() return { name = name } end
				held[execute] = true
				Flush.new("metrics_typing", function() answered = answered + 1 end).run(state, context, execute, false)
			end
			K.settle()
			kept()
			collectgarbage()
			collectgarbage()
			H.assert_eq(answered, follows and 1 or 0, name)
			H.assert_nil(next(held), name .. ": the request is not kept with the callback")
			H.assert_eq(type(kept), "function")
		end
	end)

	H.it("answer the first page ever opened (flush-first-page)", function()
		local state, context = page(owner(false))
		local controller = Flush.new("metrics_typing", function() end)
		local function ask() return controller.run(state, context, function() return { name = "first" } end, false) end
		H.assert_eq(ask(), { name = "first" })
		controller.close(1)
		H.assert_nil(ask())
		context.epoch = 2
		H.assert_eq(ask(), { name = "first" })
	end)

	H.it("refuse a write owner that cannot say whether it is done, and name the refusal (flush-unreadable)", function()
		for _, reader in ipairs({ "is_flush_pending", "has_flush_debt" }) do
			local K = owner(false)
			K[reader] = function() error(false) end
			H.assert_nil(Flush.status(K), reader)
			local state, context = page(K)
			local lines = logged(function()
				H.assert_nil(Flush.new("metrics_typing", function() end).run(state, context, function() return {} end, false))
			end)
			H.assert_contains(lines[1], "error bridge.metrics_flush ")
		end
	end)
end)

H.describe("the typing statistics page", function()
	--- Runs a body on the page's bridge as the daemon first loads it.
	local function fresh(body)
		local restore = H.keep_loaded({ TYPING })
		package.loaded[TYPING] = nil
		local ok, failure = pcall(function()
			local bridge = require(TYPING)
			bridge._legend = function() return nil end
			body(bridge)
		end)
		restore()
		if not ok then error(failure, 0) end
	end

	--- What one poll logs above the debug level, with a history whole or not.
	local function poll(bridge, incomplete)
		local K = owner(false)
		local state, context = page(K)
		K.get_dashboard_payload = function()
			return { metrics_manifest = {}, metrics_manifest_incomplete = incomplete or nil }
		end
		K.get_today_payload = function() return { today = {} } end
		local said = {}
		for _, line in ipairs(logged(function() bridge.on_message({ action = "refresh" }, state, context) end)) do
			if not line:find("^debug") then said[#said + 1] = line end
		end
		return said
	end

	H.it("says once that its history is incomplete, then that it is whole again (typing-incomplete)", function()
		fresh(function(bridge)
			local first = poll(bridge, true)
			H.assert_eq(#first, 1)
			H.assert_contains(first[1], "warn bridge.metrics_typing Typing metrics history read incomplete")
			H.assert_eq(poll(bridge, true), {})
			local whole = poll(bridge, false)
			H.assert_eq(#whole, 1)
			H.assert_contains(whole[1], "read complete again")
			H.assert_eq(poll(bridge, false), {})
		end)
	end)

	H.it("does not call a first whole history complete again (typing-complete)", function()
		fresh(function(bridge) H.assert_eq(poll(bridge, false), {}) end)
	end)

	H.it("stops counting hotstrings once it is closed (typing-closed)", function()
		fresh(function(bridge)
			local K, turns, steps = owner(false), {}, 0
			local state = page(K)
			bridge._defer = function(run) turns[#turns + 1] = run; return true end
			K.open_hotstring_usage = function()
				return { step = function() steps = steps + 1; return true end, usage = function() return {} end }
			end
			bridge.on_message({ action = "hotstring_usage", request_id = 1 }, state, { app_name = "metrics_typing" })
			H.assert_eq(steps, 1)
			bridge.on_window_closed(1)
			table.remove(turns, 1)()
			H.assert_eq({ steps, #turns }, { 1, 0 })
		end)
	end)
end)

H.describe("the statistics menu", function()
	local MENU, RENDERER = "metrics.ui.menu.metrics", "menu.engine.manifest_menu"

	H.it("is left out when the menu cannot read its manifest (menu-no-manifest)", function()
		for _, failure in ipairs({ function() error("unreadable") end, function() return true end,
			function() error({ code = 1 }) end }) do
			local restore, previous = H.keep_loaded({ MENU, RENDERER }), package.preload[RENDERER]
			package.loaded[MENU], package.loaded[RENDERER] = nil, nil
			package.preload[RENDERER] = failure
			local ok, built = pcall(function() return require(MENU).build({}) end)
			package.preload[RENDERER] = previous
			restore()
			H.assert_true(ok, tostring(built))
			H.assert_nil(built)
		end
	end)
end)

H.describe("statistics submenu over a figure without a reason", function()
	H.it("stays usable, and the log asks for the reason (menu-reason)", function()
		local function unmeasured() return { measured = false } end
		Menu.with({ apps = { "kate" }, keystats = { tap_click_availability = unmeasured } }, function(menu)
			H.assert_true(menu.row("kate") ~= nil)
			H.assert_contains(menu.lines[1].text, "an unmeasured metric names its reason")
		end)
	end)
end)

H.describe("statistics submenu without a window to open", function()
	H.it("signs its refusal with its own name (menu-signed)", function()
		Menu.with({ context = { webview = false } }, function(menu)
			local signed
			package.loaded["core.logger.engine.shim"].error = function(tag) signed = tag end
			menu.row("métriques de frappe").fn()
			H.assert_eq(signed, "metrics.ui.menu.metrics")
		end)
	end)
end)
