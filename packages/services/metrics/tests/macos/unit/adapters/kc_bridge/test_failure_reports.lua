--- tests/unit/metrics/adapters/kc_bridge/test_failure_reports.lua

--- What the bridge releases, credits and writes to the log when a read, a watcher
--- or a folder refuses.
local helpers = require("tests.helpers")
local fixture = require("tests.support.kc_bridge_fixture")

--- Runs a scenario on a loaded bridge with a recording log and log manager.
local function with_bridge(callback)
	fixture.with_context(function(ctx)
		ctx.bridge, ctx.rows, ctx.lines = ctx.load(), {}, {}
		local logger = package.loaded["core.logger.engine.logger"]
		for _, level in ipairs({ "warn", "error" }) do
			logger[level] = function(_, message, ...) ctx.lines[#ctx.lines + 1] = string.format(message, ...) end
		end
		ctx.log_manager = {
			log_karabiner_press = function(kc) ctx.rows[#ctx.rows + 1] = kc end,
			log_karabiner_release = function() end,
		}
		function ctx.init()
			return ctx.bridge.init({ active_app_name = "Notes" }, ctx.log_manager, {}, {},
				function() return true end)
		end
		function ctx.logged(fragment)
			return table.concat(ctx.lines, "\n"):find(fragment, 1, true) ~= nil
		end
		callback(ctx)
	end)
end

--- Replaces the ledger reader for one call and restores it on every outcome.
local function with_reader(handle, operation)
	local open = io.open
	io.open = function(path, mode)
		if mode == "r" then return handle end
		return open(path, mode)
	end
	local ok, failure = pcall(operation)
	io.open = open
	assert(ok, failure)
end

helpers.describe("KC bridge reads and reports", function()
	helpers.it("credits the complete line that precedes one still being written", function()
		with_bridge(function(ctx)
			helpers.assert_eq(ctx.init(), true)
			local writer = io.open(ctx.root .. "/metrics/karabiner_kc.log", "a")
			writer:write("a\nb")
			writer:close()
			ctx.watcher_callback()
			helpers.assert_eq(ctx.rows, { 0 })
			ctx.append("")
			ctx.watcher_callback()
			helpers.assert_eq(ctx.rows, { 0, 1 })
		end)
	end)

	helpers.it("closes the ledger when its end cannot be measured", function()
		with_bridge(function(ctx)
			helpers.assert_eq(ctx.init(), true)
			local closed = 0
			with_reader({ seek = function() return nil, "no seek" end,
				close = function() closed = closed + 1; return true end }, ctx.watcher_callback)
			helpers.assert_eq(closed, 1)
			helpers.assert_eq(ctx.logged("close after EOF probe failure"), false)
		end)
	end)

	helpers.it("warns when the managed keys cannot be rebuilt from its arguments", function()
		with_bridge(function(ctx)
			helpers.assert_eq(ctx.bridge.refresh_managed_set(nil, {}), false)
			helpers.assert_true(ctx.logged("refresh_managed_set: invalid arguments"))
		end)
	end)

	helpers.it("names the watcher as the producer of a failed drain", function()
		with_bridge(function(ctx)
			helpers.assert_eq(ctx.init(), true)
			with_reader({ seek = function() return 1 end, read = function() error("disk gone") end,
				close = function() return true end }, ctx.watcher_callback)
			helpers.assert_true(ctx.logged("(watcher)"), table.concat(ctx.lines, "\n"))
			helpers.assert_true(ctx.logged("disk gone"))
		end)
	end)

	helpers.it("reports the value a watcher start refused with", function()
		with_bridge(function(ctx)
			_G.hs.pathwatcher.new = function()
				return { start = function() return "refused-by-host" end, stop = function() end }
			end
			helpers.assert_eq(ctx.init(), false)
			helpers.assert_true(ctx.logged("Path watcher start failed: refused-by-host"),
				table.concat(ctx.lines, "\n"))
		end)
	end)

end)

helpers.describe("KC bridge restart and stop reports", function()
	helpers.it("says why a restart could not prove the end of the ledger", function()
		with_bridge(function(ctx)
			helpers.assert_eq(ctx.init(), true)
			ctx.bridge.stop()
			with_reader(nil, function() helpers.assert_eq(ctx.bridge.start(), false) end)
			helpers.assert_true(ctx.logged("cannot prove EOF resync"), table.concat(ctx.lines, "\n"))
		end)
	end)

	helpers.it("reports the folder it could not create", function()
		with_bridge(function(ctx)
			package.loaded["core.fs.adapters.file_system"] = {
				prepare_parent_for_create = function() return false, "read-only volume" end }
			ctx.init()
			helpers.assert_true(ctx.logged("cannot create the folder"), table.concat(ctx.lines, "\n"))
			helpers.assert_true(ctx.logged("read-only volume"))
		end)
	end)

	helpers.it("answers a stop as incomplete when only the watcher refuses to stop", function()
		with_bridge(function(ctx)
			helpers.assert_eq(ctx.init(), true)
			local watcher = ctx.watchers[1]
			local stop = watcher.stop
			watcher.stop = function() error("busy") end
			helpers.assert_eq(ctx.bridge.stop(), false)
			watcher.stop = stop
			helpers.assert_eq(ctx.bridge.stop(), true)
		end)
	end)
end)
