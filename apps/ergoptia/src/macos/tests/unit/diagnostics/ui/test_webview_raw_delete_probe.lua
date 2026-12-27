--- tests/unit/diagnostics/ui/test_webview_raw_delete_probe.lua

--- ==============================================================================
--- MODULE: Raw WebView Delete Probe Refusal Controls
--- DESCRIPTION:
--- Runs the raw binding reproduction against controlled ports. It reports
--- "observed" only for one visible opted-in window that closed once and was
--- consumed; every other answer publishes an error and leaves nothing running.
--- ==============================================================================

local helpers = require("tests.helpers")
local driver = helpers.driver_root():gsub("[/\\]$", "")
local ids = require("core.text.engine.repo_paths").ids
local repo = driver:sub(1, #driver - #ids["ergoptia.macos"] - 1)
local SCRIPT = repo .. "/" .. ids.tools .. "/diagnostics/macos_webview_raw_delete.lua"

--- Runs the queued callbacks in time order until none is left.
local function drain(world)
	for _ = 1, 2000 do
		local best
		for index, entry in ipairs(world.queue) do
			if not best or entry.at < world.queue[best].at then best = index end
		end
		if not best then return end
		local entry = table.remove(world.queue, best)
		world.clock = entry.at
		if not entry.stopped then entry.callback() end
	end
end

--- Builds the one native window the probe asks for.
local function native_view(world)
	local methods = {}
	local view = assert(io.tmpfile()); assert(view:close())
	function methods.deleteOnClose(self, value)
		local reply = world.fault("delete_on_close", value)
		if reply ~= nil then return reply end
		if value == nil then return world.opted end
		world.opted = value
		return self
	end
	function methods.windowStyle(self, style) world.style = style; return self end
	function methods.windowTitle(self, title) world.title = title; return self end
	function methods.windowCallback(self, callback) world.callback = callback; return self end
	function methods.show(self) world.visible = true; return self end
	function methods.isVisible() return world.fault("hidden") == nil and world.visible end
	function methods.hide(self) world.visible = false; world.hidden = true; return self end
	function methods.delete()
		world.deletes = world.deletes + 1
		if world.fault("delete") then return end
		world.callback("focusChange", view)
		world.callback("closing", world.fault("closing_view") or view)
		world.fault("closed", view)
		debug.setmetatable(view, nil)
	end
	debug.setmetatable(view, { __index = methods })
	return view
end

--- Starts the actual script against a controlled world.
local function start(faults)
	local world = { queue = {}, clock = 0, deletes = 0, written = {}, delays = {}, faults = faults or {} }
	world.fault = function(name, ...)
		local hook = world.faults[name]
		if hook then return hook(world, ...) end
	end
	world.config = { output_dir = "/out", nonce = "nonce-1", source_revision = "rev-1", expected_version = "1.2.3" }
	local hs = { processInfo = { version = "1.2.3", processID = 9 },
		screen = { mainScreen = function() return not world.fault("screen") and {} or nil end } }
	hs.timer = { doAfter = function(delay, callback)
		if world.fault("timer", delay) then return nil end
		world.delays[delay] = true
		local entry = { at = world.clock + delay, callback = callback }
		world.queue[#world.queue + 1] = entry
		return { stop = function() entry.stopped = true end }
	end }
	hs.webview = { new = function(frame, preferences)
		world.frame, world.preferences = frame, preferences
		local reply = world.fault("new")
		if reply ~= nil then return reply or nil end
		world.view = native_view(world)
		return world.view
	end }
	local env = setmetatable({ hs = hs }, { __index = _G })
	env._G = env
	hs.json = {
		read = function(path)
			assert(path == SCRIPT:match("^(.+)/[^/]+$") .. "/webview-config.json", "foreign configuration: " .. path)
			return world.config
		end,
		write = function(value, path, pretty, replace)
			assert(pretty == true and replace == true)
			if world.fault("write") then return false end
			world.written[path] = value
			return true
		end,
	}
	env.require = function(name)
		assert(name == "hs.json", "unexpected module " .. name)
		return hs.json
	end
	env.os = { rename = function(from, to)
		if world.fault("rename") then return nil end
		world.written[to], world.written[from] = world.written[from], nil
		return true
	end }
	world.env = env
	world.fault("prepare", env)
	assert(loadfile(SCRIPT, "t", env))()
	return world
end

local function outcome(faults)
	local world = start(faults)
	drain(world)
	return world.written["/out/result.json"], world
end

local function refused(reason, faults, field)
	local receipt, world = outcome(faults)
	helpers.assert_not_nil(receipt, "no receipt for " .. reason)
	helpers.assert_eq(receipt.status, "error", "reported as observed: " .. reason)
	local text = tostring(receipt[field or "error"])
	helpers.assert_true(text:find(reason, 1, true) ~= nil, "expected " .. reason .. ", said " .. text)
	for _, entry in ipairs(world.queue) do helpers.assert_true(entry.stopped == true, "timer left running") end
	return receipt, world
end

helpers.describe("raw webview delete probe healthy run", function()
	helpers.it("publishes one exact observation of the opted-in delete", function()
		local receipt, world = outcome()
		helpers.assert_eq(receipt, {
			schema_version = 1, contract = "native.webview-raw-delete", nonce = "nonce-1", status = "observed",
			source_revision = "rev-1", pid = 9, version = "1.2.3", runtime = "native Hammerspoon",
			features = { visible_before = true, native_opt_in = true, close_callback_count = 1,
				userdata_consumed = true, runloop_continued = true },
			cleanup = { windows_consumed = true, timers_stopped = true },
			ucc_userdata_gc = "unmeasured; no controller constructed",
		})
		helpers.assert_eq(world.deletes, 1)
		helpers.assert_eq(world.opted, true)
		helpers.assert_nil(world.written["/out/result.json.tmp"])
		helpers.assert_eq(world.frame, { x = 80, y = 80, w = 260, h = 160 })
		helpers.assert_eq(world.preferences, {})
		helpers.assert_eq(world.style, { "titled", "closable" })
		helpers.assert_true(type(world.title) == "string" and world.title ~= "")
		helpers.assert_true(world.delays[45] and world.delays[0.1])
		helpers.assert_eq(next(world.env.ERGOPTI_WEBVIEW_RAW_DELETE_PROBE.timers), nil)
	end)

	helpers.it("waits until the window is really consumed", function()
		local view, held
		local receipt, world = outcome({ closed = function(state, exact)
			view, held = exact, getmetatable(exact)
			state.queue[#state.queue + 1] = { at = state.clock + 3,
				callback = function() debug.setmetatable(view, nil) end }
		end, delete = function(state)
			state.callback("closing", state.view)
			local exact = state.view
			state.queue[#state.queue + 1] = { at = state.clock + 3,
				callback = function() debug.setmetatable(exact, nil) end }
			return true
		end })
		helpers.assert_eq(receipt.status, "observed")
		helpers.assert_true(world.clock > 3)
	end)

	helpers.it("retains only pending timers while it runs", function()
		local world = start({ delete = function() return true end })
		for _ = 1, 3 do
			local entry = table.remove(world.queue, 2)
			world.clock = entry.at
			entry.callback()
		end
		local held = 0
		for _ in pairs(world.env.ERGOPTI_WEBVIEW_RAW_DELETE_PROBE.timers) do held = held + 1 end
		helpers.assert_eq(held, #world.queue)
	end)
end)

helpers.describe("raw webview delete probe refusals", function()
	local cases = {
		{ "unexpected raw native runtime", { prepare = function(w) w.config.expected_version = "9" end } },
		{ "raw control has no native GUI screen", { screen = function() return true end } },
		{ "assertion failed", { new = function() return false end } },
		{ "raw native webview unavailable", { new = function()
			return { deleteOnClose = function() return false end } end } },
		{ "raw opt-in refused", { delete_on_close = function(_, value) if value == true then return false end end } },
		{ "raw opt-in refused", { delete_on_close = function(_, value) if value == nil then return false end end } },
		{ "raw control was not visibly presented", { hidden = function() return true end } },
		{ "raw close borrowed a different native window", { closing_view = function() return {} end } },
		{ "raw close callback was not exact-once", { closed = function(w, view) w.callback("closing", view) end } },
		{ "raw close callback was not exact-once", { delete = function(w) debug.setmetatable(w.view, nil) return true end } },
		{ "raw native observation deadline exceeded", { delete = function() return true end } },
		{ "raw native timer refused", { timer = function(_, delay) return delay == 0.1 end } },
	}
	for index, case in ipairs(cases) do
		helpers.it(index .. " " .. case[1], function()
			local receipt = refused(case[1], case[2])
			helpers.assert_eq(receipt.features.userdata_consumed, false)
			helpers.assert_eq(receipt.features.runloop_continued, false)
		end)
	end

	helpers.it("gives up after 45 s", function()
		local _, world = refused("raw native observation deadline exceeded", { delete = function() return true end })
		helpers.assert_true(world.clock >= 45 and world.clock < 46)
	end)

	helpers.it("reports what it had observed before the refusal", function()
		local receipt = refused("raw control was not visibly presented", { hidden = function() return true end })
		helpers.assert_eq(receipt.features.visible_before, false)
		helpers.assert_eq(receipt.features.native_opt_in, true)
		local early = refused("raw opt-in refused", { delete_on_close = function() return false end })
		helpers.assert_eq(early.features.native_opt_in, false)
		helpers.assert_eq(early.features.close_callback_count, 0)
	end)

	helpers.it("opts a still live window out before it hides and deletes it", function()
		local _, world = refused("raw control was not visibly presented", { hidden = function() return true end })
		helpers.assert_eq(world.opted, false)
		helpers.assert_eq(world.hidden, true)
		helpers.assert_nil(getmetatable(world.view))
	end)

	local function hidden() return true end
	for _, case in ipairs({
		{ "raw cleanup opt-out refused", { hidden = hidden,
			delete_on_close = function(_, value) if value == false then return false end end } },
		{ "raw cleanup opt-out did not persist", { hidden = hidden, delete_on_close = function(w, value)
			if value == nil and w.opted == false then return true end end } },
		{ "raw cleanup retained its userdata", { hidden = hidden, delete = function() return true end } },
	}) do
		helpers.it("reports " .. case[1], function()
			local receipt = refused(case[1], case[2], "cleanup_error")
			helpers.assert_eq(receipt.cleanup.windows_consumed, false)
		end)
	end

	helpers.it("cleans a live window from the shutdown callback", function()
		local world = start()
		world.env.hs.shutdownCallback()
		helpers.assert_nil(getmetatable(world.view))
		for _, entry in ipairs(world.queue) do helpers.assert_true(entry.stopped == true) end
	end)

	for _, case in ipairs({ { "write", "raw result staging refused" }, { "rename", "raw result publication refused" } }) do
		helpers.it("raises " .. case[2] .. " and publishes nothing", function()
			local world = start({ [case[1]] = function() return true end, delete = function() return true end })
			local ok, detail = pcall(drain, world)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find(case[2], 1, true) ~= nil, tostring(detail))
			helpers.assert_nil(world.written["/out/result.json"])
		end)
	end

	helpers.it("runs no observation step once an outcome is published", function()
		local deletes = 0
		local world = start({ delete = function(state)
			deletes = deletes + 1
			if deletes == 1 then
				-- The measured delete reports a foreign window and keeps its own.
				state.callback("closing", {})
				return true
			end
		end })
		drain(world)
		helpers.assert_nil(world.env.ERGOPTI_WEBVIEW_RAW_DELETE_PROBE.consumed)
		helpers.assert_eq(world.written["/out/result.json"].features.userdata_consumed, false)
	end)

	helpers.it("publishes one outcome when the cleanup itself reports a second fault", function()
		local writes = 0
		local world = start({ write = function() writes = writes + 1 end,
			closing_view = function(state) state.borrowed = (state.borrowed or 0) + 1
				if state.borrowed <= 2 then return {} end end,
			delete = function(state)
				if not state.borrowed then state.callback("closing", {}); return true end
			end })
		drain(world)
		helpers.assert_eq(writes, 1)
	end)

	helpers.it("publishes the first outcome only and runs no step after it", function()
		local world = start({ new = function() return false end })
		local first = world.written["/out/result.json"]
		helpers.assert_eq(first.status, "error")
		world.written["/out/result.json"] = nil
		drain(world)
		helpers.assert_nil(world.written["/out/result.json"])
	end)
end)
