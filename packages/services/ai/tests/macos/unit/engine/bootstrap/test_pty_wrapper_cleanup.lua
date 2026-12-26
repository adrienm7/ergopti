--- tests/unit/ai/engine/bootstrap/test_pty_wrapper_cleanup.lua

--- ==============================================================================
--- MODULE: PTY Wrapper Cleanup Debt
--- DESCRIPTION:
--- The wrapper file belongs to the module until the system confirms that it is
--- closed and unlinked. These cases script the native answers and read the exact
--- order of native calls, so a skipped close, a second unlink or a wrapper
--- published over an old debt shows up.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bootstrap_unit_fixture")

local THROW = {}

--- Runs a scenario over scripted native file calls.
--- @param callback function fn(module, native, records). native.answers[name] is the
---   packed answer of tmpname, open, write, close or remove; native.calls lists the calls.
local function with_native(callback)
	local native = { answers = {}, calls = {}, allocated = 0 }
	local function perform(name, detail, default)
		native.calls[#native.calls + 1] = detail and name .. " " .. detail or name
		local answer = native.answers[name]
		if answer == nil then return default end
		if answer[1] == THROW then error(answer[2], 0) end
		return table.unpack(answer, 1, answer.n)
	end
	local open, tmpname, remove = io.open, os.tmpname, os.remove
	local ok, failure = xpcall(function()
		Fixture.with_module("ai.engine.bootstrap.pty_process_group", {}, function(module, records)
			os.tmpname = function()
				native.allocated = native.allocated + 1
				return perform("tmpname", nil, "/tmp/wrapper-" .. native.allocated)
			end
			os.remove = function(path) return perform("remove", path, true) end
			io.open = function(path, mode)
				local file = {}
				function file:write(text) native.written = text; return perform("write", path, self) end
				function file:close() return perform("close", path, true) end
				return perform("open", path .. " " .. tostring(mode), file)
			end
			callback(module, native, records)
		end)
	end, debug.traceback)
	io.open, os.tmpname, os.remove = open, tmpname, remove
	if not ok then error(failure, 0) end
end

--- Takes the calls made since the last read.
local function calls(native)
	local made = native.calls
	native.calls = {}
	return made
end

local function answer(...) return table.pack(...) end

local FIRST, SECOND = "/tmp/wrapper-1", "/tmp/wrapper-2"

--- Leaves one unclosed wrapper behind.
local function refuse_close(module, native, refusal)
	native.answers.close = refusal
	helpers.assert_eq(table.pack(module.create("Installer")), { n = 2, nil, "wrapper close refused" })
	calls(native)
end

helpers.describe("PTY wrapper publication", function()
	helpers.it("publishes a written and closed wrapper, then unlinks it once", function()
		with_native(function(module, native, records)
			helpers.assert_eq(table.pack(module.create("Installer")), { n = 2, FIRST, nil })
			helpers.assert_eq(calls(native), { "tmpname", "open " .. FIRST .. " w", "write " .. FIRST, "close " .. FIRST })
			helpers.assert_eq(module.remove(FIRST), true)
			helpers.assert_eq(calls(native), { "remove " .. FIRST })
			helpers.assert_eq(module.retry_cleanup(), true)
			helpers.assert_eq(calls(native), {}, "a settled wrapper leaves nothing to retry")
			helpers.assert_eq(records, {})
		end)
	end)

	helpers.it("has nothing to remove without a path", function()
		with_native(function(module, native)
			helpers.assert_eq(module.remove(nil), true)
			helpers.assert_eq(module.remove(""), true)
			helpers.assert_eq(calls(native), {})
		end)
	end)

	helpers.it("opens nothing when no path can be allocated", function()
		for _, case in ipairs({
			{ answer(THROW, "no temp"), "no temp" }, { answer(THROW, FIRST), FIRST },
			{ answer(""), "" }, { answer(nil), "nil" }, { answer(7), "7" },
		}) do
			with_native(function(module, native, records)
				native.answers.tmpname = case[1]
				local path, detail = module.create("Installer")
				helpers.assert_nil(path)
				helpers.assert_contains(detail, case[2])
				helpers.assert_eq(calls(native), { "tmpname" })
				helpers.assert_eq(#Fixture.texts(records, "error"), 1)
			end)
		end
	end)

	helpers.it("unlinks the allocated path when it cannot be opened, and says why", function()
		for _, case in ipairs({
			{ answer(nil, "denied"), "denied" }, { answer(false), "false" }, { answer(nil), "nil" },
			{ answer(THROW, "exploded"), "exploded" },
		}) do
			with_native(function(module, native, records)
				native.answers.open = case[1]
				local path, detail = module.create("Installer")
				helpers.assert_nil(path)
				helpers.assert_contains(detail, case[2])
				helpers.assert_eq(calls(native), { "tmpname", "open " .. FIRST .. " w", "remove " .. FIRST })
				helpers.assert_eq(#Fixture.texts(records, "error"), 1)
			end)
		end
	end)

	helpers.it("closes then unlinks a wrapper that could not be written, and says why", function()
		for _, case in ipairs({
			{ answer(nil, "disk full"), "disk full" }, { answer(false), "false" }, { answer(nil), "nil" },
			{ answer(THROW, "exploded"), "exploded" },
		}) do
			with_native(function(module, native, records)
				native.answers.write = case[1]
				local path, detail = module.create("Installer")
				helpers.assert_nil(path)
				helpers.assert_contains(detail, case[2])
				helpers.assert_eq(calls(native), { "tmpname", "open " .. FIRST .. " w", "write " .. FIRST,
					"close " .. FIRST, "remove " .. FIRST })
				helpers.assert_eq(#Fixture.texts(records, "error"), 1)
				helpers.assert_eq(module.retry_cleanup(), true)
				helpers.assert_eq(calls(native), {})
			end)
		end
	end)
end)

helpers.describe("PTY wrapper cleanup debt", function()
	helpers.it("never unlinks a wrapper that did not confirm its close", function()
		for _, refusal in ipairs({ answer(nil, "busy"), answer(false), answer(1), answer(THROW, "busy") }) do
			with_native(function(module, native, records)
				refuse_close(module, native, refusal)
				helpers.assert_eq(module.remove(FIRST), false)
				helpers.assert_eq(module.retry_cleanup(), false)
				helpers.assert_eq(calls(native), { "close " .. FIRST, "close " .. FIRST })
				-- One line for each refused close and one for the refused publication.
				helpers.assert_eq(#Fixture.texts(records, "error"), 4)
				native.answers.close = nil
				helpers.assert_eq(module.remove(FIRST), true)
				helpers.assert_eq(calls(native), { "close " .. FIRST, "remove " .. FIRST })
				helpers.assert_eq(module.retry_cleanup(), true)
				helpers.assert_eq(calls(native), {})
			end)
		end
	end)

	helpers.it("names the native reason of a refused close and unlink", function()
		with_native(function(module, native, records)
			refuse_close(module, native, answer(nil, "close reason"))
			helpers.assert_contains(Fixture.texts(records, "error")[1], "close reason")
			native.answers.close = nil
			native.answers.remove = answer(nil, "unlink reason")
			module.remove(FIRST)
			local errors = Fixture.texts(records, "error")
			helpers.assert_contains(errors[#errors], "unlink reason")
			native.answers.remove = answer(THROW, "unlink exploded")
			module.remove(FIRST)
			errors = Fixture.texts(records, "error")
			helpers.assert_contains(errors[#errors], "unlink exploded")
		end)
	end)

	helpers.it("keeps the close debt of one wrapper out of the removal of another", function()
		with_native(function(module, native)
			module.create("Installer")
			calls(native)
			native.answers.close = answer(nil, "busy")
			helpers.assert_nil(module.create("Installer"))
			calls(native)
			helpers.assert_eq(module.remove(FIRST), true)
			helpers.assert_eq(calls(native), { "remove " .. FIRST })
			helpers.assert_eq(module.retry_cleanup(), false)
			helpers.assert_eq(calls(native), { "close " .. SECOND })
		end)
	end)
end)

helpers.describe("PTY wrapper cleanup retry", function()
	helpers.it("retries only the unlink once the close is confirmed", function()
		with_native(function(module, native)
			refuse_close(module, native, answer(nil, "busy"))
			native.answers.close = nil
			native.answers.remove = answer(nil, "denied")
			helpers.assert_eq(module.remove(FIRST), false)
			helpers.assert_eq(calls(native), { "close " .. FIRST, "remove " .. FIRST })
			helpers.assert_eq(module.retry_cleanup(), false)
			helpers.assert_eq(calls(native), { "remove " .. FIRST })
			native.answers.remove = nil
			helpers.assert_eq(module.retry_cleanup(), true)
			helpers.assert_eq(calls(native), { "remove " .. FIRST })
			helpers.assert_eq(module.retry_cleanup(), true)
			helpers.assert_eq(calls(native), {})
		end)
	end)

	helpers.it("reports the retry unsettled when the close passes and the unlink does not", function()
		with_native(function(module, native)
			refuse_close(module, native, answer(nil, "busy"))
			native.answers.close = nil
			native.answers.remove = answer(1)
			helpers.assert_eq(module.retry_cleanup(), false)
			helpers.assert_eq(calls(native), { "close " .. FIRST, "remove " .. FIRST })
		end)
	end)

	helpers.it("keeps a failed write's unclosed wrapper until close and unlink pass", function()
		with_native(function(module, native)
			native.answers.write = answer(nil, "disk full")
			native.answers.close = answer(nil, "busy")
			helpers.assert_eq(table.pack(module.create("Installer")), { n = 2, nil, "disk full" })
			helpers.assert_eq(calls(native), { "tmpname", "open " .. FIRST .. " w", "write " .. FIRST, "close " .. FIRST })
			native.answers.close = nil
			helpers.assert_eq(module.retry_cleanup(), true)
			helpers.assert_eq(calls(native), { "close " .. FIRST, "remove " .. FIRST })
		end)
	end)

	helpers.it("allocates no successor while an unlink is owed", function()
		with_native(function(module, native, records)
			module.create("Installer")
			native.answers.remove = answer(nil, "denied")
			helpers.assert_eq(module.remove(FIRST), false)
			calls(native)
			helpers.assert_eq(table.pack(module.create("Installer")), { n = 2, nil, "prior wrapper cleanup unsettled" })
			helpers.assert_eq(calls(native), { "remove " .. FIRST })
			-- The first removal, its retry and the blocked creation.
			helpers.assert_eq(#Fixture.texts(records, "error"), 3)
			native.answers.remove = nil
			helpers.assert_eq(module.create("Installer"), SECOND)
			helpers.assert_eq(calls(native), { "remove " .. FIRST, "tmpname", "open " .. SECOND .. " w",
				"write " .. SECOND, "close " .. SECOND })
		end)
	end)
end)
