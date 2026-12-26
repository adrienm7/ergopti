--- tests/unit/platform/system/test_accessibility_copies_probe_mutation.lua

--- ==============================================================================
--- MODULE: Accessibility Copies Probe, Run For Real
--- DESCRIPTION:
--- Runs the shell probe the adapter spawns, with its two macOS-only tools
--- replaced by fakes over real directories, and pins what each answer and each
--- refused request tells the caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")
local shell_quote = require("core.text.engine.utils_core").shell_quote

local MODULES = { "onboarding.adapters.accessibility_copies", "core.process.adapters.shell_runner" }
local ID = "org.example.runtime"
local LSREGISTER = "/System/Library/Frameworks/CoreServices.framework/Frameworks/"
	.. "LaunchServices.framework/Support/lsregister"

--- Runs body against a fresh adapter over a recording shell runner.
--- @param body function Receives the adapter and the recorded spawns.
local function with_probe(body)
	helpers.with_fresh_modules(MODULES, function()
		local spawns = {}
		package.loaded["core.process.adapters.shell_runner"] = {
			spawn = function(executable, args, on_done)
				spawns[#spawns + 1] = { executable = executable, args = args, on_done = on_done }
				return { start = function() return true end }
			end,
		}
		body(require("onboarding.adapters.accessibility_copies"), spawns)
	end)
end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
end

local function capture(command)
	local pipe = assert(io.popen(command, "r"))
	local output = pipe:read("*a")
	local ok, _, code = pipe:close()
	return output, ok and 0 or code
end

local function run(command)
	local _, code = capture(command)
	assert(code == 0, "setup command failed: " .. command)
end

--- Builds a scratch Mac: bundles with their requirement, a Spotlight answer and
--- a LaunchServices dump, then runs body with a function that probes it.
--- @param body function Receives the fake Mac.
local function with_mac(body)
	with_probe(function(copies, spawns)
		local root = helpers.temp_dir() .. "/accessibility-copies-" .. tostring(os.time()) .. tostring(math.random(1e9))
		run("/bin/mkdir -p " .. shell_quote(root))
		local real = capture("cd " .. shell_quote(root) .. " && /bin/pwd -P"):gsub("\n$", "")
		local mac = { root = real }

		function mac.bundle(name, requirement)
			local path = real .. "/" .. name
			run("/bin/mkdir -p " .. shell_quote(path))
			if requirement then write(path .. "/.requirement", "designated => " .. requirement .. "\n") end
			return path
		end

		--- @return string stdout, number exit_code of the adapter's own script.
		function mac.probe(own, spotlight, registered)
			write(real .. "/spotlight", table.concat(spotlight or {}, "\n") .. "\n")
			local records = {}
			for _, record in ipairs(registered or {}) do
				records[#records + 1] = string.format("-----\npath:       %s (0x1a2b)\nidentifier: %s\n",
					record[1], record[2] or ID)
			end
			write(real .. "/dump", table.concat(records))
			write(real .. "/codesign", "#!/bin/sh\n/bin/cat \"$3/.requirement\" 2>/dev/null\n")
			write(real .. "/mdfind", "#!/bin/sh\n[ \"$1\" = \"kMDItemCFBundleIdentifier == '" .. ID
				.. "'\" ] && /bin/cat " .. shell_quote(real .. "/spotlight") .. "\n")
			write(real .. "/lsregister", "#!/bin/sh\n[ \"$1\" = -dump ] && /bin/cat "
				.. shell_quote(real .. "/dump") .. "\n")
			run("/bin/chmod +x " .. shell_quote(real .. "/codesign") .. " " .. shell_quote(real .. "/mdfind")
				.. " " .. shell_quote(real .. "/lsregister"))

			assert(copies.find(ID, own, function() end))
			local args = spawns[#spawns].args
			local script = args[2]:gsub("/usr/bin/codesign", function() return shell_quote(real .. "/codesign") end)
				:gsub("/usr/bin/mdfind", function() return shell_quote(real .. "/mdfind") end)
			local command = { "/bin/sh", "-c", shell_quote(script), shell_quote(args[3]), shell_quote(args[4]),
				shell_quote(args[5]), shell_quote(real .. "/lsregister"), shell_quote(args[7]) }
			return capture(table.concat(command, " ") .. " 2>/dev/null")
		end

		local ok, err = xpcall(body, debug.traceback, mac)
		run("/bin/rm -rf " .. shell_quote(real))
		if not ok then error(err, 0) end
	end)
end

helpers.describe("accessibility copies probe, run for real", function()
	helpers.it("prints each differently signed copy of either registry, once", function()
		with_mac(function(mac)
			local own = mac.bundle("Own App.app", "local")
			local indexed = mac.bundle("Indexed Copy.app", "ci")
			local registered = mac.bundle("Registered.app", "other")
			local same = mac.bundle("Same Signature.app", "local")
			local foreign = mac.bundle("Foreign.app", "foreign")
			local out, code = mac.probe(own,
				{ indexed, own, same, mac.root .. "/Deleted.app", mac.bundle("Folder", "ci") },
				{ { registered }, { indexed }, { foreign, "org.other" } })
			helpers.assert_eq(code, 0)
			helpers.assert_eq(out, indexed .. "\n" .. registered .. "\n")
		end)
	end)

	helpers.it("never reports the running copy reached through a link", function()
		with_mac(function(mac)
			local own = mac.bundle("Own.app", "local")
			run("/bin/ln -s " .. shell_quote(own) .. " " .. shell_quote(mac.root .. "/Link.app"))
			local out, code = mac.probe(mac.root .. "/Link.app", { own }, {})
			helpers.assert_eq(code, 0)
			helpers.assert_eq(out, "")
		end)
	end)

	helpers.it("answers that nothing can be compared without its own requirement", function()
		with_mac(function(mac)
			local copy = mac.bundle("Copy.app", "ci")
			for _, own in ipairs({ mac.bundle("Unsigned.app"), mac.root .. "/Vanished.app" }) do
				local out, code = mac.probe(own, { copy }, {})
				helpers.assert_eq(code, 3, own)
				helpers.assert_eq(out, "", own)
			end
		end)
	end)

	helpers.it("spawns the script under its own name with the system lsregister", function()
		with_probe(function(copies, spawns)
			copies.find(ID, "/Applications/Own.app", function() end)
			helpers.assert_eq(spawns[1].args[3], "accessibility_copies", "the shell names itself in its errors")
			helpers.assert_eq(spawns[1].args[6], LSREGISTER)
		end)
	end)

	helpers.it("parses no output as no copy", function()
		with_probe(function(copies)
			helpers.assert_eq(copies.parse(nil), {})
		end)
	end)

	helpers.it("shows the probe's standard output when its error stream is empty", function()
		with_probe(function(copies, spawns)
			local details = {}
			copies.find(ID, "/Applications/Own.app", function(_, detail) details[#details + 1] = detail end)
			spawns[1].on_done(9, "killed by the watchdog", "")
			helpers.assert_eq(details, { "the copy probe exited with 9: killed by the watchdog" })
		end)
	end)

	helpers.it("refuses a caller bug before spawning, blamed on the caller", function()
		with_probe(function(copies, spawns)
			local done = function() end
			for _, case in ipairs({
				{ "bundle_id must be a plain bundle identifier", function() copies.find("a b", "/App.app", done) end },
				{ "own_path must be an absolute path", function() copies.find(ID, "App.app", done) end },
				{ "on_done must be a function", function() copies.find(ID, "/App.app") end },
				{ "on_done must be a function", function() copies.find(ID, "/App.app", "done") end },
			}) do
				local err = Log.raised(case[2])
				helpers.assert_contains(err, "test_accessibility_copies_probe_mutation.lua:")
				helpers.assert_contains(err, "accessibility_copies.find: " .. case[1])
			end
			helpers.assert_eq(#spawns, 0)
		end)
	end)
end)
