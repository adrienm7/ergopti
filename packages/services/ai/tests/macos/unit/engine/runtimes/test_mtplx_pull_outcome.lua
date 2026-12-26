--- tests/unit/ai/engine/runtimes/test_mtplx_pull_outcome.lua

--- ==============================================================================
--- MODULE: Outcome of an MTPLX Pack Download
--- DESCRIPTION:
--- A pulled pack is reported with no error; a failed pull keeps the message of the
--- tool, or its exit code when the tool said nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local REPO = "owner/pack"

--- Pulls one pack over a fake host.
--- @param status integer Exit code of the pull.
--- @param line string|nil One line the tool printed.
--- @return table answer { ok, err }
local function pull(status, line)
	local name = "ai.engine.runtimes.mtplx"
	local saved = package.loaded[name]
	package.loaded[name] = nil
	local answers = {}
	local ran, failure = pcall(function()
		local Mtplx = require(name)
		local real_paths = require("core.fs.engine.paths")
		local child
		Mtplx.set_host({
			getenv = function(key) return key == "HOME" and "/Users/me" or nil end,
			driver_root = function() return "/drv" end,
			shared_path = function(relative) return real_paths.shared(relative) end,
			read_file = function(path)
				local handle = assert(io.open(path, "rb"))
				local content = handle:read("*a")
				handle:close()
				return content
			end,
			mode = function(path) return not path:find("transfer", 1, true) and "file" or nil end,
			spawn = function(_, on_exit, on_line)
				child = { on_exit = on_exit, on_line = on_line }
				return {}
			end,
		})
		assert(Mtplx.pull(REPO, nil, function(...) answers[#answers + 1] = { ok = (...), err = select(2, ...) } end))
		if line then child.on_line(line) end
		child.on_exit(status)
	end)
	package.loaded[name] = saved
	if not ran then error(failure, 0) end
	helpers.assert_eq(#answers, 1)
	return answers[1]
end

helpers.describe("MTPLX pack download: what its waiter is told", function()
	helpers.it("gives no error for a pulled pack (lua-success-errors)", function()
		helpers.assert_eq(pull(0), { ok = true })
	end)

	helpers.it("gives the exit code of a silent failure (lua-success-errors)", function()
		helpers.assert_eq(pull(3), { ok = false, err = "exit 3" })
	end)

	helpers.it("gives the tool's own message when it has one (lua-success-errors)", function()
		helpers.assert_eq(pull(3, '{"event":"failed","message":"disk full"}'), { ok = false, err = "disk full" })
	end)
end)
