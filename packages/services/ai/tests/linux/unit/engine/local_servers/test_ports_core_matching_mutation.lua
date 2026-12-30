--- tests/unit/ai/engine/local_servers/test_ports_core_matching_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Process Matching And Base URL Boundaries
--- DESCRIPTION:
--- Pins the process lookup pattern, its compiled matcher, the descriptor match
--- and the base URL port rewriting of ai/engine/local_servers/ports_core.lua:
--- each escaped operator, each edge of a file name and each refused pattern.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("ai.engine.local_servers.ports_core")

-- The operators of an extended regular expression a literal must escape
local OPERATORS = { "^", "$", ".", "[", "]", "|", "(", ")", "*", "+", "?", "{", "}", "\\" }

--- Builds one lookup entry.
--- @param names table Process names.
--- @param lines table Command-line fragments.
--- @return table entry
local function entry(names, lines)
	return { descriptor = { process_names = names, command_lines = lines } }
end

--- Asserts the exact verdict of a matcher on several command lines.
--- @param matches function Receives a command line, returns a boolean.
--- @param cases table Command line -> boolean.
local function assert_verdicts(matches, cases)
	for command, expected in pairs(cases) do helpers.assert_eq(matches(command), expected, command) end
end





-- =====================================
-- =====================================
-- ======= 1/ Lookup Pattern ===========
-- =====================================
-- =====================================

helpers.describe("Process lookup pattern (ports-core-mutation)", function()
	helpers.it("lists every name as a whole file name then every fragment, in catalogue order", function()
		helpers.assert_eq(Ports.process_pattern({ entry({ "one", "two" }, { "-m one" }), entry({}, { "x y" }), entry({ "z" }, {}) }),
			"(^|/)one(\\.exe)?( |$)|(^|/)two(\\.exe)?( |$)|-m one|x y|(^|/)z(\\.exe)?( |$)")
	end)

	helpers.it("refuses a catalogue without any process", function()
		for _, entries in ipairs({ {}, { entry({}, {}) } }) do
			local err = helpers.assert_throws(function() Ports.process_pattern(entries) end)
			helpers.assert_contains(tostring(err), "local server process lookup has no process name")
		end
	end)

	for _, operator in ipairs(OPERATORS) do
		helpers.it("escapes the operator " .. operator .. " and reads it back as a literal", function()
			local literal = "a" .. operator .. "b"
			local escaped = "a\\" .. operator .. "b"
			helpers.assert_eq(Ports.process_pattern({ entry({ literal }, { literal }) }),
				"(^|/)" .. escaped .. "(\\.exe)?( |$)|" .. escaped)
			local by_fragment = Ports.process_matcher(escaped .. "|other")
			assert_verdicts(by_fragment, { ["x" .. literal .. "x"] = true, ["other"] = true, ["axb"] = false, ["ab"] = false })
			local by_name = Ports.process_matcher("(^|/)" .. escaped .. "(\\.exe)?( |$)|other")
			assert_verdicts(by_name, { ["/bin/" .. literal] = true, ["other"] = true, ["/bin/axb"] = false })
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 2/ Compiled Matcher =========
-- =====================================
-- =====================================

helpers.describe("Process matcher (ports-core-mutation)", function()
	helpers.it("needs a pattern", function()
		for _, pattern in ipairs({ "", 5, false }) do
			local err = helpers.assert_throws(function() Ports.process_matcher(pattern) end)
			helpers.assert_contains(tostring(err), "process_matcher: a pattern is required")
		end
	end)

	helpers.it("refuses every unescaped operator", function()
		for _, operator in ipairs(OPERATORS) do
			if operator ~= "|" and operator ~= "\\" then
				local pattern = "a" .. operator .. "b"
				local err = helpers.assert_throws(function() Ports.process_matcher(pattern) end, pattern)
				helpers.assert_contains(tostring(err), "process pattern operator outside its grammar: " .. pattern)
			end
		end
	end)

	helpers.it("refuses a grouped alternation as one alternative", function()
		local err = helpers.assert_throws(function() Ports.process_matcher("a(b|c)d") end)
		helpers.assert_contains(tostring(err), "process pattern operator outside its grammar: a(b|c)d")
	end)

	helpers.it("splits right after an escaped operator", function()
		assert_verdicts(Ports.process_matcher("srv\\.|other"), { ["srv."] = true, ["other"] = true, ["srv"] = false })
	end)

	helpers.it("refuses text around the form of a process name", function()
		for _, pattern in ipairs({ "x(^|/)a(\\.exe)?( |$)", "(^|/)a(\\.exe)?( |$)x" }) do
			helpers.assert_contains(tostring(helpers.assert_throws(function() Ports.process_matcher(pattern) end, pattern)),
				"process pattern operator outside its grammar: " .. pattern)
		end
	end)

	helpers.it("refuses a lone trailing backslash and an empty alternative", function()
		helpers.assert_contains(tostring(helpers.assert_throws(function() Ports.process_matcher("ab\\") end)),
			"process pattern ends with a lone backslash")
		for _, pattern in ipairs({ "a||b", "|a", "a|" }) do
			helpers.assert_contains(tostring(helpers.assert_throws(function() Ports.process_matcher(pattern) end)),
				"process pattern has an empty alternative", pattern)
		end
	end)

	helpers.it("a name matches only as the whole file name of an executable", function()
		assert_verdicts(Ports.process_matcher("(^|/)Srv(\\.exe)?( |$)"), {
			["srv"] = true, ["SRV --port 1"] = true, ["/usr/bin/srv"] = true, ["/usr/bin/srv.exe"] = true,
			["srv.EXE --port 1"] = true, ["srv.exe.exe"] = false, ["srv.exex"] = false, ["srv.ex"] = false,
			["srvx"] = false, ["srv-server"] = false, ["xsrv"] = false, ["python3 srv"] = false, ["srv/other"] = false,
			-- A later occurrence counts when the first one is part of another name
			["/opt/srvx/srv"] = true, ["/opt/xsrv/srv --port 1"] = true, ["/opt/xsrv/srvx"] = false, [""] = false,
		})
	end)

	helpers.it("a name finds an occurrence that overlaps a refused one", function()
		assert_verdicts(Ports.process_matcher("(^|/)a/a(\\.exe)?( |$)"), { ["xa/a/a"] = true, ["xa/a/ab"] = false })
		-- The very next character may start the occurrence that counts
		assert_verdicts(Ports.process_matcher("(^|/)//(\\.exe)?( |$)"), { ["x///"] = true, ["x//"] = false })
	end)

	helpers.it("a fragment matches anywhere, in any case, as plain text", function()
		assert_verdicts(Ports.process_matcher("-m Srv|vLLM serve"), {
			["python3 -m srv"] = true, ["-M SRV.api"] = true, ["/bin/python vllm SERVE x"] = true,
			["python3 -m other"] = false, ["vllm"] = false,
		})
	end)

	helpers.it("tries every name before the fragments and answers false for an absent command", function()
		local matches = Ports.process_matcher("(^|/)one(\\.exe)?( |$)|(^|/)two(\\.exe)?( |$)|three")
		assert_verdicts(matches, { ["one"] = true, ["/two"] = true, ["x three"] = true, ["four"] = false })
		helpers.assert_eq(matches(nil), false)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Descriptor Match =========
-- =====================================
-- =====================================

helpers.describe("Descriptor match (ports-core-mutation)", function()
	--- Binds M.matches to one descriptor.
	--- @param names table
	--- @param lines table
	--- @return function matches
	local function matcher(names, lines)
		local descriptor = entry(names, lines).descriptor
		return function(command) return Ports.matches(descriptor, command) end
	end

	helpers.it("a name is the whole file name after either path separator", function()
		assert_verdicts(matcher({ "Srv" }, {}), {
			["srv"] = true, ["SRV --port 1"] = true, ["/usr/bin/srv"] = true, ["C:\\Tools\\srv.exe"] = true,
			["C:\\Tools\\SRV.EXE --port 1"] = true, ["srv.exe"] = true, ["C:\\Tools\\srv"] = true,
			["srvx"] = false, ["srv.exex"] = false, ["srv.exe.exe"] = false, ["srvxexe"] = false, ["xsrv"] = false,
			["xsrv.exe"] = false, ["python3 srv"] = false, ["/srv/other"] = false, [""] = false,
			["/opt/xsrv/srv"] = true, ["/opt/srvx/srv x"] = true, ["/opt/srv.d/srv.exe"] = true, ["/opt/xsrv/srvx"] = false,
		})
	end)

	helpers.it("a name is plain text and may overlap a refused occurrence", function()
		assert_verdicts(matcher({ "a/a" }, {}), { ["xa/a/a"] = true, ["xa/a/ab"] = false })
		assert_verdicts(matcher({ "//" }, {}), { ["x///"] = true, ["x//"] = false })
		assert_verdicts(matcher({ "s.v" }, {}), { ["/bin/s.v"] = true, ["/bin/srv"] = false })
	end)

	helpers.it("a fragment is a plain substring in any case", function()
		assert_verdicts(matcher({}, { "-m Srv.api", "other serve" }), {
			["python3 -M srv.API --x"] = true, ["-m srv.api"] = true, ["x other serve"] = true,
			["python3 -m srvxapi"] = false, ["other"] = false,
		})
	end)

	helpers.it("any name or fragment of the descriptor is enough", function()
		assert_verdicts(matcher({ "one", "two" }, { "three" }),
			{ ["/one"] = true, ["/two"] = true, ["xthree"] = true, ["xone"] = false, ["four"] = false })
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Base URL =================
-- =====================================
-- =====================================

helpers.describe("Base URL port (ports-core-mutation)", function()
	helpers.it("replaces the port and keeps the scheme, host and path", function()
		local cases = {
			{ "http://127.0.0.1:8000/v1", nil, "http://127.0.0.1:9/v1" },
			{ "https://localhost:8000", nil, "https://localhost:9" },
			{ "http://[::1]:8000/v1", nil, "http://[::1]:9/v1" },
			{ "https://[fe80::2]:8000", nil, "https://[fe80::2]:9" },
			{ "http://localhost/v1", nil, "http://localhost:9/v1" },
			{ "http://localhost/a:80/b", nil, "http://localhost:9/a:80/b" },
			{ "http://127.0.0.1:8000/v1", "[::1]", "http://[::1]:9/v1" },
			{ "http://[::1]:8000/v1", "127.0.0.1", "http://127.0.0.1:9/v1" },
			{ "http://localhost/v1", "[::1]", "http://[::1]:9/v1" },
		}
		for _, case in ipairs(cases) do helpers.assert_eq(Ports.with_port(case[1], 9, case[2]), case[3], case[1]) end
	end)

	helpers.it("refuses a base URL without an http host", function()
		for _, url in ipairs({ "ftp://127.0.0.1:8000", "127.0.0.1:8000", "http:///v1", "xhttp://h:80", "xhttp://[::1]:80" }) do
			helpers.assert_contains(tostring(helpers.assert_throws(function() Ports.with_port(url, 9) end, url)),
				"catalogue base_url has no host: " .. url)
		end
	end)

	helpers.it("reads the catalogue port of the host, within the TCP range", function()
		helpers.assert_eq(Ports.default_port("http://127.0.0.1:8000/v1"), 8000)
		helpers.assert_eq(Ports.default_port("https://localhost:1"), 1)
		helpers.assert_eq(Ports.default_port("http://localhost:65535/"), 65535)
		for _, url in ipairs({ "http://localhost/v1", "http://localhost/a:80", "http://localhost:0", "http://localhost:65536",
			"ftp://localhost:80", "xhttp://localhost:80" }) do
			helpers.assert_contains(tostring(helpers.assert_throws(function() Ports.default_port(url) end, url)),
				"catalogue base_url names no port: " .. url)
		end
	end)
end)
