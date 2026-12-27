--- tests/unit/metrics/adapters/kc_bridge/test_refusal_causes.lua

--- ==============================================================================
--- MODULE: Karabiner Ledger Refusal Causes
--- DESCRIPTION:
--- When the persistence gate, the hand-off folder or the ledger refuses,
--- metrics.adapters.kc_bridge loads all the same, records no key it may not
--- record, and gives the system's cause.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.kc_bridge_fixture")

local CAUSE = "injected cause"

--- Runs a scenario on a loaded bridge that records its warnings and errors.
local function with_bridge(callback)
	fixture.with_context(function(ctx)
		ctx.bridge, ctx.rows, ctx.lines = ctx.load(), {}, {}
		local logger = package.loaded["core.logger.engine.logger"]
		for _, level in ipairs({ "warn", "error" }) do
			logger[level] = function(_, message, ...) ctx.lines[#ctx.lines + 1] = string.format(message, ...) end
		end
		local sink = {
			log_karabiner_press = function(keycode) ctx.rows[#ctx.rows + 1] = keycode end,
			log_karabiner_release = function(keycode) ctx.rows[#ctx.rows + 1] = keycode end,
		}
		function ctx.init(gate)
			return ctx.bridge.init({}, sink, {}, {}, gate or function() return true end)
		end
		function ctx.causes()
			local _, count = table.concat(ctx.lines, "\n"):gsub(CAUSE, "")
			return count
		end
		callback(ctx)
	end)
end

--- Replaces io.open for one mode during one call.
local function with_open(refused_mode, answer, body)
	local real = io.open
	io.open = function(path, mode, ...)
		if mode == refused_mode then return answer(real, path) end
		return real(path, mode, ...)
	end
	local ok, failure = pcall(body)
	io.open = real
	if not ok then error(failure, 0) end
end

helpers.describe("KC bridge persistence gate", function()
	helpers.it("records neither press nor release when the gate raises, and says why each time", function()
		with_bridge(function(ctx)
			ctx.init(function() error(CAUSE) end)
			ctx.append("a")
			ctx.append("U:a")
			ctx.watcher_callback()
			helpers.assert_eq(ctx.rows, {})
			helpers.assert_eq(ctx.causes(), 2)
		end)
	end)

	helpers.it("refuses a shared state that is no table, then accepts the right one", function()
		with_bridge(function(ctx)
			local gate = function() return true end
			helpers.assert_eq(ctx.bridge.init("state", nil, {}, {}, gate), false)
			helpers.assert_eq(#ctx.watchers, 0)
			helpers.assert_eq(ctx.init(gate), true)
		end)
	end)
end)

helpers.describe("KC bridge hand-off folder", function()
	helpers.it("loads and gives the cause when the folder cannot be prepared", function()
		with_bridge(function(ctx)
			local port = { prepare_parent_for_create = function() error(CAUSE) end }
			package.loaded["core.fs.adapters.file_system"] = port
			helpers.assert_eq(ctx.init(), true)
			helpers.assert_true(ctx.causes() >= 1, "the first start must name the refusal")
			ctx.bridge.stop()
			ctx.lines = {}
			local handle = assert(io.open(ctx.root .. "/metrics/karabiner_kc.log", "a"))
			handle:close()
			helpers.assert_eq(ctx.bridge.start(), true)
			helpers.assert_eq(ctx.causes(), 1)
		end)
	end)

	helpers.it("gives the cause of a folder that refused only the first time", function()
		with_bridge(function(ctx)
			local calls = 0
			package.loaded["core.fs.adapters.file_system"] = { prepare_parent_for_create = function()
				calls = calls + 1
				if calls == 1 then return false, CAUSE end
				return true
			end }
			helpers.assert_eq(ctx.init(), true)
			helpers.assert_eq(ctx.causes(), 1)
		end)
	end)

	helpers.it("loads and gives the cause when the ledger cannot be created", function()
		with_bridge(function(ctx)
			with_open("a", function() return nil, CAUSE end, function()
				helpers.assert_eq(ctx.init(), true)
			end)
			helpers.assert_true(ctx.causes() >= 1, table.concat(ctx.lines, "\n"))
		end)
	end)

	helpers.it("closes every ledger it creates", function()
		with_bridge(function(ctx)
			local opened, closed = 0, 0
			with_open("a", function(real, path)
				local file = real(path, "a")
				opened = opened + 1
				return { close = function() closed = closed + 1; return file:close() end }
			end, ctx.init)
			helpers.assert_true(opened > 0)
			helpers.assert_eq(closed, opened)
		end)
	end)
end)

helpers.describe("KC bridge unmeasured ledger and malformed actions", function()
	helpers.it("gives the cause of each refusal of a drain, and reads the lines later", function()
		local refusals = {
			{ function() return nil, CAUSE end, function() return true end },
			{ function() error(CAUSE) end, function() return true end },
			{ function() return nil, "no size" end, function() return nil, CAUSE end },
			{ function() return nil, "no size" end, function() error(CAUSE) end },
		}
		for index, refusal in ipairs(refusals) do
			with_bridge(function(ctx)
				ctx.init()
				ctx.append("a")
				with_open("r", function() return { seek = refusal[1], close = refusal[2] } end, ctx.watcher_callback)
				helpers.assert_eq(ctx.causes(), 1, "refusal " .. index)
				helpers.assert_eq(ctx.rows, {})
				ctx.watcher_callback()
				helpers.assert_eq(ctx.rows, { 0 }, "refusal " .. index)
			end)
		end
	end)

	helpers.it("claims the valid keys of an action whose other entries are malformed", function()
		with_bridge(function(ctx)
			local events = { 5, true, {}, { key_code = 7 }, { key_code = "a" } }
			helpers.assert_eq(ctx.bridge.refresh_managed_set({ k = { tap = "mixed", hold = "none" } },
				{ { id = "mixed", karabiner_to = events } }), true)
			helpers.assert_eq(ctx.bridge.get_stats().suppressed, 1)
			helpers.assert_true(ctx.bridge.is_ke_managed_output_kc(0))
		end)
	end)
end)
