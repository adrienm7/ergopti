--- tests/unit/core/logger/adapters/test_boot_journal_files.lua

--- ==============================================================================
--- MODULE: Boot Journal File and Path Contract Tests
--- DESCRIPTION:
--- The boot journal is what remains when the driver dies before its logger works,
--- so a refused write must be reported as refused, every handle must be closed,
--- and the policy the redactor needs must be read completely or not at all.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNERS = { "core.logger.adapters.boot_journal", "core.logger.engine.logger" }

--- Loads the real journal; the logger double only marks what it redacted.
--- @param callback function Receives the module.
local function with_journal(callback)
	helpers.with_fresh_modules(OWNERS, function()
		package.loaded["core.logger.engine.logger"] = {
			redact_message = function(text) return "<" .. text .. ">" end,
			FALLBACK_BOOT_LOG_FILE = "/logs/fallback.log",
		}
		callback(require("core.logger.adapters.boot_journal"))
	end)
end

--- A Lua file double that records its calls and refuses the operations named.
--- @param calls table Ordered call log.
--- @param refusals table Operation name to "nil" or "raise".
local function file_double(calls, refusals, content)
	local function operation(name, result)
		return function(self, argument)
			assert(type(self) == "table", name .. " needs its file")
			calls[#calls + 1] = argument == nil and name or name .. ":" .. argument
			if refusals[name] == "raise" then error(name .. " raised", 0) end
			if refusals[name] == "nil" then return nil, name .. " refused" end
			return result == nil and self or result
		end
	end
	return { write = operation("write"), flush = operation("flush"), close = operation("close", true),
		read = operation("read", content) }
end

--- assert() prefixes its message with the raising line, which is no contract.
local function without_position(detail)
	return type(detail) == "string" and detail:gsub("^.-%.lua:%d+: ", "") or detail
end

helpers.describe("boot journal write_now", function()
	for _, case in ipairs({
		{ "a complete write", {}, { true }, { "write:line", "flush", "close" } },
		{ "a refused write", { write = "nil" }, { false, "write refused" }, { "write:line", "close" } },
		{ "a raising write", { write = "raise" }, { false, "write raised" }, { "write:line", "close" } },
		{ "a refused flush", { flush = "nil" }, { false, "flush refused" }, { "write:line", "flush", "close" } },
		{ "a refused close", { close = "nil" }, { false, "close refused" }, { "write:line", "flush", "close" } },
		{ "a raising close", { close = "raise" }, { false, "close refused" }, { "write:line", "flush", "close" } },
	}) do
		helpers.it("reports " .. case[1] .. " and always closes the file", function()
			with_journal(function(journal)
				local calls, opened = {}, {}
				local result = table.pack(journal.write_now(function(path, mode)
					opened[#opened + 1] = path .. " " .. mode
					return file_double(calls, case[2])
				end, "/logs/a.log", "wb", "line"))
				helpers.assert_eq({ result[1], (without_position(result[2])) }, case[3])
				helpers.assert_eq(calls, case[4])
				helpers.assert_eq(opened, { "/logs/a.log wb" })
			end)
		end)
	end

	helpers.it("names the reason a file could not be opened", function()
		with_journal(function(journal)
			for _, case in ipairs({
				{ function() return nil, "Permission denied" end, "Permission denied" },
				{ function() error("open raised", 0) end, "open raised" },
			}) do
				local written, detail = journal.write_now(case[1], "/logs/a.log", "ab", "line")
				helpers.assert_eq({ written, detail }, { false, case[2] })
			end
		end)
	end)
end)

helpers.describe("boot journal privacy policy", function()
	--- Reads the policy through a replaced io.open.
	local function read_policy(journal, root, refusals, content)
		local original, calls, opened = io.open, {}, {}
		io.open = function(path, mode)
			opened[#opened + 1] = path .. " " .. tostring(mode)
			if refusals.open then return nil, "missing policy" end
			return file_double(calls, refusals, content)
		end
		local ok, result = pcall(journal.read_privacy_policy, root)
		io.open = original
		return ok, result, calls, opened
	end

	helpers.it("returns the whole canonical file and closes it", function()
		with_journal(function(journal)
			local ok, raw, calls, opened = read_policy(journal, "/shared", {}, "{}\n")
			helpers.assert_eq({ ok, raw }, { true, "{}\n" })
			helpers.assert_eq(calls, { "read:*a", "close" })
			helpers.assert_eq(opened, { "/shared/diagnostics/data/redaction.json rb" })
		end)
	end)

	helpers.it("raises on every incomplete read, after closing the file", function()
		with_journal(function(journal)
			for _, case in ipairs({
				{ { read = "nil" } }, { { read = "raise" } }, { { close = "nil" } }, { { close = "raise" } }, { {}, 17 },
			}) do
				local ok, _, calls = read_policy(journal, "/shared", case[1], case[2] or "{}")
				helpers.assert_eq(ok, false)
				helpers.assert_eq(calls, { "read:*a", "close" })
			end
			local ok, err = read_policy(journal, "/shared", { open = true })
			helpers.assert_eq({ ok, (without_position(err)) }, { false, "missing policy" })
		end)
	end)

	helpers.it("refuses a missing shared root before touching a file", function()
		with_journal(function(journal)
			for _, root in ipairs({ "", 5, false }) do
				local ok, _, _, opened = read_policy(journal, root, {}, "{}")
				helpers.assert_eq(ok, false, tostring(root))
				helpers.assert_eq(opened, {}, tostring(root))
			end
		end)
	end)
end)

helpers.describe("boot journal path description", function()
	helpers.it("tells a folder, a link, a broken link and an absent path apart", function()
		with_journal(function(journal)
			local previous, seen = rawget(_G, "hs"), {}
			local function describe(path, attributes, absolute)
				_G.hs = { fs = {
					symlinkAttributes = function(candidate)
						seen[#seen + 1] = candidate
						return attributes(candidate)
					end,
					pathToAbsolute = absolute or function() error("only a link is resolved") end,
				} }
				return journal.describe_path(path)
			end
			local function mode(value) return function() return { mode = value } end end
			local ok, err = pcall(function()
				helpers.assert_eq(describe("/a/b//", mode("directory")), "directory")
				helpers.assert_eq(describe("/a/b", mode("file")), "file")
				helpers.assert_eq(seen, { "/a/b", "/a/b" })
				helpers.assert_eq(describe("/a", function() return nil end), "absent")
				helpers.assert_eq(describe("/a", function() error("denied") end), "absent")
				helpers.assert_eq(describe("/a/", mode("link"), function(path) return "/real" .. path end),
					"symbolic link to /real/a")
				helpers.assert_eq(describe("/a", mode("link"), function() return nil end),
					"symbolic link to a missing target")
				helpers.assert_eq(describe("/a", mode("link"), function() error("dangling") end),
					"symbolic link to a missing target")
				for _, path in ipairs({ "", 5, false }) do
					helpers.assert_eq(describe(path, mode("directory")), "unknown", tostring(path))
				end
				for _, native in ipairs({ { fs = nil }, 5 }) do
					_G.hs = native
					helpers.assert_eq(journal.describe_path("/a"), "unknown")
				end
			end)
			_G.hs = previous
			if not ok then error(err, 0) end
		end)
	end)
end)

helpers.describe("boot journal append", function()
	helpers.it("stamps, redacts and appends to the fallback log by default", function()
		with_journal(function(journal)
			local original_open, original_date, original_getenv = io.open, os.date, os.getenv
			local opened, calls, asked = {}, {}, {}
			io.open = function(path, mode)
				opened[#opened + 1] = path .. " " .. mode
				return file_double(calls, {})
			end
			os.date = function(format) return "date(" .. format .. ")" end
			os.getenv = function(name) asked[#asked + 1] = name return "/logs/launcher.log" end
			local ok, err = pcall(function()
				helpers.assert_eq(journal.append("START", "Core"), true)
			end)
			io.open, os.date, os.getenv = original_open, original_date, original_getenv
			if not ok then error(err, 0) end
			helpers.assert_eq(opened, { "/logs/fallback.log ab", "/logs/launcher.log ab" })
			helpers.assert_eq(asked, { "ERGOPTI_LAUNCHER_LOG_FILE" })
			helpers.assert_eq({ calls[1], calls[4] }, {
				"write:date(%Y-%m-%d %H:%M:%S) [START] [init] <Core>\n",
				"write:[date(%Y-%m-%d %H:%M:%S)] embedded Hammerspoon boot START: <Core>\n",
			})
		end)
	end)

	helpers.it("writes only the fallback log without a launcher log path", function()
		for _, launcher in ipairs({ "", false }) do
			with_journal(function(journal)
				local opened = {}
				journal.configure_for_tests({
					clock = function() return "T" end,
					getenv = function() return launcher or nil end,
					open = function(path) opened[#opened + 1] = tostring(path) return file_double({}, {}) end,
				})
				helpers.assert_eq(journal.append("INFO", "x"), true)
				helpers.assert_eq(opened, { "/logs/fallback.log" })
			end)
		end
	end)
end)

helpers.describe("boot journal native scripting state", function()
	--- Records one runtime and returns the journal message.
	local function recorded(runtime)
		local message = nil
		with_journal(function(journal)
			journal.configure_for_tests({
				clock = function() return "T" end,
				getenv = function() return nil end,
				open = function()
					return { write = function(self, text) message = text return self end,
						flush = function(self) return self end, close = function() return true end }
				end,
			})
			helpers.assert_eq(journal.record_native_scripting_state(runtime), true)
		end)
		return message
	end
	local function expected(pid, getter, allowed, bridge)
		return "T [INFO] [init] <Native scripting server: pid=" .. pid .. "; getter=" .. getter .. "; allowed="
			.. allowed .. "; bridge=" .. bridge .. "; handler_registration=unobserved; handler_entry=unobserved.>\n"
	end

	helpers.it("records nothing as known without a native runtime", function()
		helpers.assert_eq(recorded(nil), expected("unknown", "missing", "unknown", "missing"))
		helpers.assert_eq(recorded({}), expected("unknown", "missing", "unknown", "missing"))
	end)

	helpers.it("accepts exactly the process ids an integer can carry", function()
		for _, case in ipairs({
			{ 1, "1" }, { 4321, "4321" }, { 2 ^ 53 - 1, "9007199254740991" },
			{ 0, "unknown" }, { 2 ^ 53, "unknown" }, { 0.5, "unknown" }, { "7", "unknown" },
		}) do
			helpers.assert_eq(recorded({ processInfo = { processID = case[1] }, __appleScriptRunString = print }),
				expected(case[2], "missing", "unknown", "callable"), tostring(case[1]))
		end
	end)
end)

return true
