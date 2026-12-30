--- tests/unit/settings/preferences/test_owned_programs_mutation.lua

--- ==============================================================================
--- MODULE: Owned Programs Details
--- DESCRIPTION:
--- Every owned program with and without the private prefix, the refusal of an
--- unusable prefix or name, the one PATH notice, and the availability check on
--- real files and on both shapes os.execute answers with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.settings.module_doubles")

local PATH_NOTICE = "info settings.engine.preferences.owned_programs: No private runtime prefix "
	.. "(ERGOPTI_RUNTIME_PREFIX unset): a source run uses curl, sqlite3, openssl and zstd from PATH."

--- Runs body with a fresh resolver, a recording logger and controlled variables.
--- @param environment table Variables os.getenv answers.
--- @param body function Receives (module, logger, names asked on PATH).
local function with_programs(environment, body)
	local logger, asked = Doubles.logger(), {}
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["settings.engine.preferences.owned_programs"] = false,
	}, function()
		-- The shell runner is loaded with its real environment, then only its
		-- PATH lookup is answered here: it is the resolver's collaborator.
		local shell = require("core.process.adapters.shell_runner")
		package.loaded["core.process.adapters.shell_runner"] = setmetatable({ has_command = function(name)
			asked[#asked + 1] = name
			return name == "curl"
		end }, { __index = shell })
		Doubles.environment(environment)
		body(require("settings.engine.preferences.owned_programs"), logger, asked)
	end)
end

--- Where each program is run from.
local function resolution_cases()
	helpers.it("runs each of the five programs from the exported prefix", function()
		with_programs({ ERGOPTI_RUNTIME_PREFIX = "/opt/run" }, function(Programs, logger)
			helpers.assert_eq(Programs.prefix(), "/opt/run")
			for _, name in ipairs({ "luajit", "curl", "sqlite3", "openssl", "zstd" }) do
				helpers.assert_eq(Programs.resolve(name), "/opt/run/bin/" .. name)
				helpers.assert_eq(Programs.path(name), "/opt/run/bin/" .. name)
			end
			helpers.assert_eq(logger.lines, {}, "a packaged run has nothing to say about PATH")
		end)
	end)

	helpers.it("reads an unset or empty prefix as a source run and says so once", function()
		for _, environment in ipairs({ {}, { ERGOPTI_RUNTIME_PREFIX = "" } }) do
			with_programs(environment, function(Programs, logger)
				helpers.assert_eq(Programs.prefix(), nil)
				helpers.assert_eq(Programs.resolve("curl"), "curl")
				helpers.assert_eq(logger.lines, {}, "resolve never logs")
				helpers.assert_eq({ Programs.path("curl"), Programs.path("zstd") }, { "curl", "zstd" })
				helpers.assert_eq(logger.lines, { PATH_NOTICE })
				Programs._reset_for_test()
				Programs.path("curl")
				helpers.assert_eq(logger.lines, { PATH_NOTICE, PATH_NOTICE })
			end)
		end
	end)

	helpers.it("prefers the given environment reader", function()
		with_programs({ ERGOPTI_RUNTIME_PREFIX = "/wrong" }, function(Programs)
			local function getenv(name) return name == "ERGOPTI_RUNTIME_PREFIX" and "/given" or nil end
			helpers.assert_eq(Programs.path("curl", getenv), "/given/bin/curl")
			helpers.assert_eq(Programs.zstd_tar_option(getenv), "--use-compress-program=/given/bin/zstd")
			helpers.assert_eq(Programs.available("curl", getenv), false)
		end)
	end)

	helpers.it("refuses a relative prefix, a NUL and a program nobody packages", function()
		with_programs({}, function(Programs)
			for _, prefix in ipairs({ "opt/run", "/opt\0/run" }) do
				helpers.assert_eq(Doubles.refusal(Programs.prefix, function() return prefix end), "invalid ERGOPTI_RUNTIME_PREFIX")
			end
			helpers.assert_eq(Doubles.refusal(Programs.resolve, "tar"), "not an owned program: tar")
			helpers.assert_eq(Doubles.refusal(Programs.path, nil), "not an owned program: nil")
		end)
	end)

	helpers.it("asks PATH only for a source run", function()
		with_programs({}, function(Programs, _, asked)
			helpers.assert_eq({ Programs.available("curl"), Programs.available("zstd") }, { true, false })
			helpers.assert_eq(asked, { "curl", "zstd" })
		end)
	end)
end

--- Whether a program can be run.
local function availability_cases()
	helpers.it("tells an executable of the prefix from a plain or missing file", function()
		local prefix = os.tmpname()
		os.remove(prefix)
		prefix = prefix .. " with space"
		local quote = require("core.process.adapters.shell_runner").quote
		assert(os.execute("mkdir -p " .. quote(prefix .. "/bin") .. " && printf x > " .. quote(prefix .. "/bin/zstd")
			.. " && printf x > " .. quote(prefix .. "/bin/curl") .. " && chmod 755 " .. quote(prefix .. "/bin/curl")))
		local ok, failure = pcall(with_programs, { ERGOPTI_RUNTIME_PREFIX = prefix }, function(Programs, _, asked)
			helpers.assert_eq(Programs.available("curl"), true)
			helpers.assert_eq(Programs.available("zstd"), false)
			helpers.assert_eq(Programs.available("sqlite3"), false)
			helpers.assert_eq(asked, {}, "a packaged run never falls back to PATH")
		end)
		os.execute("rm -r " .. quote(prefix))
		if not ok then error(failure, 0) end
	end)

	helpers.it("accepts both success shapes of os.execute and neither failure shape", function()
		local execute = os.execute
		local answers = { { true, "exit", 0 }, { 0 }, { nil, "exit", 1 }, { 256 }, { 1 } }
		local seen, commands = {}, {}
		local ok, failure = pcall(with_programs, { ERGOPTI_RUNTIME_PREFIX = "/opt/run" }, function(Programs)
			for index, answer in ipairs(answers) do
				os.execute = function(command) commands[index] = command; return (table.unpack or unpack)(answer, 1, 3) end
				seen[index] = Programs.available("curl")
			end
		end)
		os.execute = execute
		if not ok then error(failure, 0) end
		helpers.assert_eq(seen, { true, true, false, false, false })
		local quoted = require("core.process.adapters.shell_runner").quote("/opt/run/bin/curl")
		for index = 1, #answers do helpers.assert_eq(commands[index], "test -x " .. quoted) end
	end)

	helpers.it("names zstd to tar only when tar would not split its path", function()
		with_programs({}, function(Programs)
			helpers.assert_eq({ Programs.zstd_tar_option() }, { "--use-compress-program=zstd" })
			local option, reason = Programs.zstd_tar_option(function() return "/opt/my run" end)
			helpers.assert_eq(option, nil)
			helpers.assert_eq(reason, "owned_zstd_path_has_blank")
		end)
	end)
end

helpers.describe("owned programs details", function()
	resolution_cases()
	availability_cases()
end)
