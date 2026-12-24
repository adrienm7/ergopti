--- tests/unit/ai/adapters/test_python_interpreter_header_formats.lua

--- ==============================================================================
--- MODULE: Native Python Resolver Header And Candidate Boundaries
--- DESCRIPTION:
--- Pins every Mach-O magic, CPU name and count limit of parse_header, the
--- candidate order and origins, the framework Python.app refusals, the log lines
--- and the default native edges (file head, link, developer link, processor).
--- ==============================================================================

local helpers = require("tests.helpers")

local function u32(value, big_endian)
	local bytes = {}
	for index = 1, 4 do bytes[index] = math.floor(value / 256 ^ (index - 1)) % 256 end
	if big_endian then bytes = { bytes[4], bytes[3], bytes[2], bytes[1] } end
	return string.char(table.unpack(bytes))
end

--- A thin Mach-O head for one raw CPU type.
local function thin(cpu, magic, big_endian)
	return u32(magic or 0xFEEDFACF, big_endian) .. u32(cpu, big_endian)
end

--- A fat head for raw CPU types; fat64 entries are 32 bytes, fat32 entries 20.
local function fat(cpus, magic)
	magic = magic or 0xCAFEBABE
	local entry = magic == 0xCAFEBABE and 20 or 32
	local parts = { u32(magic, true), u32(#cpus, true) }
	for _, cpu in ipairs(cpus) do parts[#parts + 1] = u32(cpu, true) .. string.rep("\0", entry - 4) end
	return table.concat(parts)
end

local X86, ARM = 0x01000007, 0x0100000C
local CLT_DIR = "/Library/Developer/CommandLineTools"
local CLT = CLT_DIR .. "/usr/bin/python3"
local BREW = "/opt/homebrew/bin/python3"
local ORG = "/Library/Frameworks/Python.framework/Versions/Current/bin/python3"
local LOCAL = "/usr/local/bin/python3"

local function load_resolver(logs)
	package.loaded["ai.adapters.python_interpreter"] = nil
	if logs then
		local logger = helpers.make_logger_stub()
		logger.info = function(_, format, ...) logs[#logs + 1] = "info " .. string.format(format, ...) end
		logger.error = function(_, format, ...) logs[#logs + 1] = "error " .. string.format(format, ...) end
		package.loaded["core.logger.engine.logger"] = logger
	end
	return helpers.load_with_stubs("ai.adapters.python_interpreter")
end

local SCOPE = { "ai.adapters.python_interpreter", "core.logger.engine.logger" }

--- Runs body over a modelled Mac; files maps path to header bytes.
local function with_mac(files, options, body)
	options = options or {}
	helpers.with_stub_scope(SCOPE, function()
		local logs = {}
		local resolver = load_resolver(logs)
		resolver._set_deps({
			read_head = function(path) return files[path] end,
			realpath = function(path) return (options.realpath or {})[path] end,
			getenv = function(name)
				if name == "DEVELOPER_DIR" then return options.developer_dir end
			end,
			select_link_target = function(path)
				if path ~= "/var/db/xcode_select_link" then return nil end
				return options.select_link
			end,
			process_arch = function() return options.arch or "arm64" end,
		})
		body(resolver, logs)
	end)
end

local function archs_of(resolver, head)
	local archs, reason = resolver.parse_header(head)
	return archs and table.concat(archs, ",") or nil, reason
end

local VERSION = "/Library/Frameworks/Python.framework/Versions/3.9"

local APP = VERSION .. "/Resources/Python.app/Contents/MacOS/Python"

local function temporary(body)
	local root = helpers.temp_dir() .. "/python-edges-" .. tostring(os.time()) .. tostring(math.random(1, 1e9))
	assert(os.execute("mkdir -p '" .. root .. "'"))
	local ok, err = xpcall(function() body(root) end, debug.traceback)
	os.execute("rm -rf '" .. root .. "'")
	if not ok then error(err, 0) end
end

local function put(path, bytes)
	local file = assert(io.open(path, "wb"))
	file:write(bytes)
	file:close()
end

helpers.describe("Mach-O header formats", function()
	helpers.it("names every known CPU type and formats an unknown one", function()
		with_mac({}, nil, function(resolver)
			local names = {
				{ 0x01000007, "x86_64" }, { 0x0100000C, "arm64" }, { 7, "i386" }, { 12, "arm" },
				{ 0x0200000C, "arm64_32" }, { 18, "ppc" }, { 0x01000012, "ppc64" }, { 0x63, "cpu_0x63" },
			}
			for _, case in ipairs(names) do
				helpers.assert_eq(archs_of(resolver, fat({ case[1] })), case[2])
				helpers.assert_eq(archs_of(resolver, thin(case[1])), case[2])
			end
		end)
	end)

	helpers.it("reads 32 and 64 bit thin headers in both byte orders", function()
		with_mac({}, nil, function(resolver)
			for _, magic in ipairs({ 0xFEEDFACF, 0xFEEDFACE }) do
				helpers.assert_eq(archs_of(resolver, thin(ARM, magic, false)), "arm64")
				helpers.assert_eq(archs_of(resolver, thin(18, magic, true)), "ppc")
				helpers.assert_eq(archs_of(resolver, thin(0x63, magic, true)), "cpu_0x63")
			end
		end)
	end)

	helpers.it("steps through 32 byte entries of a 64 bit fat header", function()
		with_mac({}, nil, function(resolver)
			helpers.assert_eq(archs_of(resolver, fat({ X86, ARM }, 0xCAFEBABF)), "x86_64,arm64")
			helpers.assert_eq(archs_of(resolver, fat({ X86, ARM, 7 }, 0xCAFEBABE)), "x86_64,arm64,i386")
		end)
	end)

	helpers.it("accepts 1 to 16 slices and refuses 0 and 17", function()
		with_mac({}, nil, function(resolver)
			local cpus = {}
			for index = 1, 16 do cpus[index] = ARM end
			helpers.assert_eq(#resolver.parse_header(fat(cpus)), 16)
			cpus[17] = ARM
			helpers.assert_eq(select(2, resolver.parse_header(fat(cpus))), "not_mach_o")
			helpers.assert_eq(select(2, resolver.parse_header(u32(0xCAFEBABE, true) .. u32(0, true))), "not_mach_o")
		end)
	end)

	helpers.it("names short, truncated, script and foreign heads", function()
		with_mac({}, nil, function(resolver)
			helpers.assert_eq(select(2, resolver.parse_header(nil)), "truncated")
			helpers.assert_eq(select(2, resolver.parse_header(string.rep("x", 7))), "truncated")
			helpers.assert_eq(select(2, resolver.parse_header(string.rep("x", 8))), "not_mach_o")
			helpers.assert_eq(select(2, resolver.parse_header("#!/bin/sh\n")), "script")
			helpers.assert_eq(select(2, resolver.parse_header(u32(0xCAFEBABE, true) .. u32(2, true) .. u32(ARM, true))),
				"truncated")
			helpers.assert_eq(archs_of(resolver, u32(0xCAFEBABE, true) .. u32(1, true) .. u32(ARM, true)), "arm64")
		end)
	end)

	helpers.it("names a missing file apart from an unreadable head", function()
		with_mac({ ["/empty"] = "", ["/thin"] = thin(ARM) }, nil, function(resolver)
			helpers.assert_eq(select(2, resolver.file_archs("/absent")), "missing")
			helpers.assert_eq(select(2, resolver.file_archs("/empty")), "truncated")
			helpers.assert_eq(resolver.file_archs("/thin")[1], "arm64")
		end)
	end)

	helpers.it("describes slice lists and reasons", function()
		with_mac({}, nil, function(resolver)
			helpers.assert_eq(resolver.describe_archs({ "x86_64", "arm64" }), "x86_64+arm64")
			helpers.assert_eq(resolver.describe_archs(nil, "script"), "script")
			helpers.assert_eq(resolver.describe_archs(nil, nil), "unknown")
		end)
	end)
end)

helpers.describe("native processor", function()
	helpers.it("normalizes the processor names and refuses others", function()
		for _, case in ipairs({ { "arm64", "arm64" }, { "arm64e", "arm64" }, { "x86_64", "x86_64" },
			{ "x86_64h", "x86_64" }, { "i386", nil }, { "", nil } }) do
			with_mac({}, { arch = case[1] }, function(resolver)
				helpers.assert_eq(resolver.native_arch(), case[2], case[1])
			end)
		end
	end)

	helpers.it("asks once, even when unknown, until the deps are replaced", function()
		with_mac({}, nil, function(resolver)
			local asked, answer = 0, "mips"
			local deps = { process_arch = function() asked = asked + 1; return answer end }
			resolver._set_deps(deps)
			helpers.assert_nil(resolver.native_arch())
			helpers.assert_nil(resolver.native_arch())
			helpers.assert_eq(asked, 1)
			answer = "arm64"
			resolver._set_deps(deps)
			helpers.assert_eq(resolver.native_arch(), "arm64")
			helpers.assert_eq(resolver.native_arch(), "arm64")
			helpers.assert_eq(asked, 2)
		end)
	end)
end)

helpers.describe("developer folder and candidates", function()
	helpers.it("takes an absolute DEVELOPER_DIR and ignores a relative one", function()
		with_mac({}, { developer_dir = "/opt/dev", select_link = "/linked" }, function(resolver)
			helpers.assert_eq(resolver.developer_dir(), "/opt/dev")
		end)
		for _, value in ipairs({ "relative/dev", "" }) do
			with_mac({}, { developer_dir = value, select_link = "/linked" }, function(resolver)
				helpers.assert_eq(resolver.developer_dir(), "/linked")
			end)
		end
	end)

	helpers.it("tries Xcode before the Command Line Tools, by their developer tool", function()
		local xcode = "/Applications/Xcode.app/Contents/Developer"
		with_mac({ [xcode .. "/usr/bin/python3"] = thin(ARM), [CLT] = thin(ARM) }, nil, function(resolver)
			helpers.assert_eq(resolver.developer_dir(), xcode)
		end)
		with_mac({ [CLT] = "" }, nil, function(resolver)
			helpers.assert_eq(resolver.developer_dir(), CLT_DIR)
		end)
		with_mac({}, nil, function(resolver)
			helpers.assert_nil(resolver.developer_dir())
		end)
	end)

	helpers.it("lists developer tools, Homebrew, python.org then /usr/local with their origins", function()
		with_mac({ [CLT] = thin(ARM) }, nil, function(resolver)
			local list = resolver.candidates()
			helpers.assert_eq(#list, 4)
			helpers.assert_eq(list[1].path, CLT)
			helpers.assert_eq(list[1].origin, "developer tools (" .. CLT_DIR .. ")")
			helpers.assert_eq(list[2].path, BREW)
			helpers.assert_eq(list[2].origin, "Homebrew (Apple silicon)")
			helpers.assert_eq(list[3].path, ORG)
			helpers.assert_eq(list[3].origin, "python.org")
			helpers.assert_eq(list[4].path, LOCAL)
			helpers.assert_eq(list[4].origin, "/usr/local")
		end)
		with_mac({}, nil, function(resolver)
			local list = resolver.candidates()
			helpers.assert_eq(#list, 3)
			helpers.assert_eq(list[1].path, BREW)
		end)
	end)

	helpers.it("lists every native interpreter in resolution order", function()
		with_mac({ [CLT] = thin(ARM), [BREW] = thin(X86), [ORG] = thin(ARM), [LOCAL] = fat({ X86, ARM }) }, nil,
			function(resolver)
				helpers.assert_eq(resolver.native_candidates(), { CLT, ORG, LOCAL })
			end)
	end)
end)

helpers.describe("interpreter inspection", function()
	helpers.it("uses the required processor over the native one", function()
		with_mac({ ["/x"] = thin(X86) }, nil, function(resolver)
			local ok, detail = resolver.inspect("/x", "x86_64")
			helpers.assert_eq(ok, true)
			helpers.assert_eq(detail.path, "/x")
			ok, detail = resolver.inspect("/x")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail.reason, "no_arm64_slice")
		end)
	end)

	helpers.it("refuses when the native processor is unknown", function()
		with_mac({ ["/x"] = thin(X86) }, { arch = "mips" }, function(resolver)
			local ok, detail = resolver.inspect("/x")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail.reason, "unknown_native_arch")
		end)
	end)

	helpers.it("accepts a framework whose Python.app is native or absent", function()
		local options = { realpath = { ["/link"] = VERSION .. "/bin/python3.9" } }
		with_mac({ ["/link"] = thin(ARM), [APP] = thin(ARM) }, options, function(resolver)
			helpers.assert_eq(resolver.inspect("/link"), true)
		end)
		with_mac({ ["/link"] = thin(ARM) }, options, function(resolver)
			helpers.assert_eq(resolver.inspect("/link"), true)
		end)
	end)

	helpers.it("refuses a framework whose Python.app is not native or unreadable", function()
		local options = { realpath = { ["/link"] = VERSION .. "/bin/python3.9" } }
		with_mac({ ["/link"] = thin(ARM), [APP] = thin(X86) }, options, function(resolver)
			local ok, detail = resolver.inspect("/link")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail.reason, "app_no_arm64_slice")
			helpers.assert_eq(detail.path, APP)
			helpers.assert_eq(detail.archs, { "x86_64" })
		end)
		with_mac({ ["/link"] = thin(ARM), [APP] = "#!/bin/sh\n" }, options, function(resolver)
			local ok, detail = resolver.inspect("/link")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail.reason, "app_script")
		end)
	end)

	helpers.it("checks the framework of an unresolvable path itself", function()
		local bin = VERSION .. "/bin/python3"
		with_mac({ [bin] = thin(ARM), [APP] = thin(X86) }, nil, function(resolver)
			helpers.assert_eq(resolver.inspect(bin), false)
		end)
	end)

	helpers.it("does not look for a Python.app outside a Versions/x/bin layout", function()
		local bin = VERSION .. "/libexec/bin/python3"
		with_mac({ [bin] = thin(ARM), [VERSION .. "/libexec/Resources/Python.app/Contents/MacOS/Python"] = thin(X86),
			[APP] = thin(X86) }, nil, function(resolver)
				helpers.assert_eq(resolver.inspect(bin), true)
			end)
	end)
end)

helpers.describe("resolution state and log lines", function()
	helpers.it("logs the chosen interpreter with its origin and slices", function()
		with_mac({ [BREW] = fat({ X86, ARM }) }, nil, function(resolver, logs)
			local path, state = resolver.resolve()
			helpers.assert_eq(path, BREW)
			helpers.assert_eq(state.native, "arm64")
			helpers.assert_eq(logs, { "info Python for helpers: " .. BREW
				.. " (Homebrew (Apple silicon), x86_64+arm64)." })
		end)
	end)

	helpers.it("records each refused interpreter with origin and reason and logs them", function()
		with_mac({ [BREW] = "#!/bin/sh\n", [LOCAL] = thin(X86) }, nil, function(resolver, logs)
			local path, state = resolver.resolve()
			helpers.assert_nil(path)
			helpers.assert_eq(state.kind, "python_not_native")
			helpers.assert_eq(state.found[1], { path = BREW, origin = "Homebrew (Apple silicon)", reason = "script" })
			helpers.assert_eq(state.found[2], { path = LOCAL, origin = "/usr/local", archs = { "x86_64" },
				reason = "no_arm64_slice" })
			helpers.assert_eq(logs, { "error No arm64 Python 3 on this Mac (python_not_native): "
				.. BREW .. " [script], " .. LOCAL .. " [x86_64]." })
		end)
	end)

	helpers.it("says none installed when nothing is found", function()
		with_mac({}, nil, function(resolver, logs)
			local _, state = resolver.resolve()
			helpers.assert_eq(state.kind, "python_missing")
			helpers.assert_eq(logs, { "error No arm64 Python 3 on this Mac (python_missing): none installed." })
		end)
	end)
end)

helpers.describe("default native edges", function()
	helpers.it("reads the head of a real file up to 4096 bytes", function()
		temporary(function(root)
			helpers.with_stub_scope(SCOPE, function()
				local resolver = load_resolver()
				local seen
				local real_parse = resolver.parse_header
				resolver.parse_header = function(head) seen = head; return real_parse(head) end
				put(root .. "/big", thin(ARM) .. string.rep("\0", 5000))
				helpers.assert_eq(resolver.file_archs(root .. "/big")[1], "arm64")
				helpers.assert_eq(#seen, 4096)
				put(root .. "/empty", "")
				helpers.assert_eq(select(2, resolver.file_archs(root .. "/empty")), "truncated")
				helpers.assert_eq(select(2, resolver.file_archs(root .. "/absent")), "missing")
			end)
		end)
	end)

	helpers.it("follows a path through hs.fs.pathToAbsolute, ignoring empty or raising answers", function()
		temporary(function(root)
			local versions = root .. "/Versions/3.9"
			assert(os.execute("mkdir -p '" .. versions .. "/Resources/Python.app/Contents/MacOS'"))
			put(versions .. "/Resources/Python.app/Contents/MacOS/Python", thin(X86))
			put(root .. "/python3", thin(ARM))
			helpers.with_stub_scope(SCOPE, function()
				local resolver = load_resolver()
				local answer
				hs.fs.pathToAbsolute = function() return answer() end
				resolver._set_deps({ process_arch = function() return "arm64" end })
				answer = function() return versions .. "/bin/python3.9" end
				helpers.assert_eq(resolver.inspect(root .. "/python3"), false)
				for _, unusable in ipairs({ function() return "" end, function() return 5 end,
					function() error("refused") end, function() return nil end }) do
					answer = unusable
					helpers.assert_eq(resolver.inspect(root .. "/python3"), true)
				end
			end)
		end)
	end)
end)

helpers.describe("default developer folder and processor edges", function()
	helpers.it("takes the developer folder from the xcode-select link only when it is a link", function()
		helpers.with_stub_scope(SCOPE, function()
			local resolver = load_resolver()
			local mode, target = "link", "/linked/Developer"
			hs.fs.symlinkAttributes = function(path, name)
				if path == "/var/db/xcode_select_link" and name == "mode" then
					if mode == "raise" then error("refused") end
					return mode
				end
			end
			hs.fs.pathToAbsolute = function()
				if target == "raise" then error("refused") end
				return target
			end
			resolver._set_deps({ getenv = function() return nil end, read_head = function() return nil end })
			helpers.assert_eq(resolver.developer_dir(), "/linked/Developer")
			mode = "directory"
			helpers.assert_nil(resolver.developer_dir())
			mode = "raise"
			helpers.assert_nil(resolver.developer_dir())
			mode = "link"
			for _, unusable in ipairs({ "", false, "raise" }) do
				target = unusable
				helpers.assert_nil(resolver.developer_dir(), tostring(unusable))
			end
		end)
	end)

	helpers.it("asks hs.processInfo, then trims uname, for the processor", function()
		helpers.with_stub_scope(SCOPE, function()
			local resolver = load_resolver()
			local commands = {}
			hs.execute = function(command) commands[#commands + 1] = command; return "x86_64\n" end
			hs.processInfo = { arch = "arm64" }
			resolver._set_deps(nil)
			helpers.assert_eq(resolver.native_arch(), "arm64")
			helpers.assert_eq(#commands, 0)
			for _, info in ipairs({ { arch = "" }, {} }) do
				hs.processInfo = info
				resolver._set_deps(nil)
				helpers.assert_eq(resolver.native_arch(), "x86_64")
			end
			helpers.assert_eq(commands[1], "/usr/bin/uname -m")
			hs.execute = function() error("refused") end
			resolver._set_deps(nil)
			helpers.assert_nil(resolver.native_arch())
			resolver._set_deps(nil)
		end)
	end)
end)

return true
