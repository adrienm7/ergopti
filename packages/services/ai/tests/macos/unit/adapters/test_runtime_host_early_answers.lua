--- tests/unit/ai/adapters/test_runtime_host_early_answers.lua

--- ==============================================================================
--- MODULE: Local Runtime Host — Early Answers, Split Lines And Its Own Root
--- DESCRIPTION:
--- A child that exits while it is still being constructed is reported like any
--- other, a line cut into pieces arrives whole, and the driver root is the
--- folder the host's own source sits under.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads the host over a task port that records its callbacks.
--- @param body function fn(host, world)
local function with_host(body)
	helpers.with_stub_scope({ "ai.adapters.runtime_host", "core.process.adapters.task_lifecycle",
		"core.logger.engine.logger" }, function()
		local world = { channels = {}, early = false }
		local logger = helpers.make_logger_stub()
		logger.info = function(channel) world.channels[#world.channels + 1] = channel end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.task_lifecycle"] = {
			native = function(_, _, done, chunk)
				if world.early then done(0) end
				world.done, world.chunk = done, chunk
				return { pid = function() return 42 end }
			end,
			start = function() return true end,
			terminate = function() return true end,
		}
		package.loaded["ai.adapters.runtime_host"] = nil
		body(helpers.load_with_stubs("ai.adapters.runtime_host"), world)
	end)
end

helpers.describe("local runtime host callbacks", function()
	helpers.it("reports a child and a kill that answered during construction", function()
		with_host(function(host, world)
			world.early = true
			local status
			local handle = host.spawn({ command = "/bin/x" }, function(code) status = code end)
			helpers.assert_eq(status, 0)
			helpers.assert_eq(handle.kill(), true)
		end)
	end)

	helpers.it("hands a line cut into pieces over whole", function()
		with_host(function(host, world)
			local lines = {}
			host.spawn({ command = "/bin/x" }, function() end, function(line) lines[#lines + 1] = line end)
			for _, piece in ipairs({ "a ", "mutated", " line\n" }) do world.chunk(nil, piece, "") end
			helpers.assert_eq(lines, { "a mutated line" })
			helpers.assert_eq(world.channels, { "ai.adapters.runtime_host" })
		end)
	end)

	helpers.it("names the folder its own source sits under as the driver root", function()
		with_host(function(host)
			local own = assert(package.searchpath("ai.adapters.runtime_host", package.path))
			local below = ("ai.adapters.runtime_host"):gsub("%.", "/") .. ".lua"
			helpers.assert_eq(host.driver_root() .. "/" .. below, own)
		end)
	end)
end)

return true
