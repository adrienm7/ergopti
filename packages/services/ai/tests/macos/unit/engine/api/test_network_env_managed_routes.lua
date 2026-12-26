--- tests/unit/ai/engine/api/test_network_env_managed_routes.lua

--- ==============================================================================
--- MODULE: Managed Receiver And Bootstrap Route Selection
--- DESCRIPTION:
--- Executes the generated shell with a recording interpreter and a fixture
--- policy: the native receiver admits or refuses the download, and the bootstrap
--- takes it only for a launcher-run install without an exported HTTPS relay.
--- ==============================================================================

local helpers = require("tests.helpers")

local POSIX = package.config:sub(1, 1) == "/"
local ACCEPTED = "__ERGOPTI_OPAQUE_ADMISSION_V1__:accepted\n"

local function sh_quote(value)
	return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function write(path, bytes)
	local file = assert(io.open(path, "wb"))
	file:write(bytes)
	file:close()
end

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local bytes = file:read("*a")
	file:close()
	return bytes
end

local function run(script, environment)
	local handle = assert(io.popen("env -u ERGOPTI_LAUNCHER_EXECUTABLE -u https_proxy -u HTTPS_PROXY "
		.. "-u all_proxy -u ALL_PROXY " .. (environment or "") .. " bash -c " .. sh_quote(script)
		.. " 2>&1; echo \"rc=$?\""))
	local output = handle:read("*a")
	handle:close()
	return output
end

--- An interpreter that records its arguments and exits with `status`.
local function with_interpreter(status, callback)
	local path, log = os.tmpname(), os.tmpname()
	os.remove(log)
	write(path, "#!/bin/sh\nprintf '%s\\n' \"$#\" \"$1\" \"$3\" > " .. sh_quote(log) .. "\nexit " .. status .. "\n")
	assert(os.execute("chmod 700 " .. sh_quote(path)))
	local ok, err = pcall(callback, path, function() return read(log) end)
	os.remove(path)
	os.remove(log)
	if not ok then error(err, 0) end
end

helpers.describe("managed receiver admission", function()
	if not POSIX then return end

	helpers.it("admits a resolving receiver and runs the next command", function()
		local NetworkEnv = require("ai.engine.api.network_env")
		local prelude = assert(NetworkEnv.managed_http_prelude("TEST"))
		with_interpreter(0, function(python, arguments)
			local output = run("PYTHON_BIN=" .. sh_quote(python) .. "; " .. prelude .. "echo __CHILD__")
			helpers.assert_eq(output, ACCEPTED .. "__CHILD__\nrc=0\n")
			local receiver = helpers.driver_root() .. "core/network/adapters/native_http.py"
			local seen = arguments()
			helpers.assert_true(seen:find("3\n-c\n", 1, true) == 1, seen)
			helpers.assert_true(seen:find(receiver, 1, true) ~= nil, seen)
		end)
	end)

	helpers.it("refuses with exit 78 and labels the reason with the tag", function()
		local NetworkEnv = require("ai.engine.api.network_env")
		local prelude = assert(NetworkEnv.managed_http_prelude("UV"))
		local output = run("PYTHON_BIN=/bin/false; " .. prelude .. "echo __CHILD__")
		helpers.assert_eq(output, "[UV] The bundled native network receiver is unavailable. No download was started.\n"
			.. "__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:unavailable:unavailable\nrc=78\n")
	end)
end)

helpers.describe("bootstrap route selection", function()
	if not POSIX then return end

	local function bootstrap(python, environment)
		local NetworkEnv = require("ai.engine.api.network_env")
		local policy = os.tmpname()
		write(policy, "apply_system_network() { echo \"__OPAQUE__ $1\"; }\n")
		local original = NetworkEnv.policy_path
		NetworkEnv.policy_path = function() return policy end
		local ok, prelude = pcall(NetworkEnv.bootstrap_prelude, "TEST", python)
		NetworkEnv.policy_path = original
		assert(ok, prelude)
		local output = run(prelude .. "echo \"__CHILD__ ${PYTHON_BIN:-unset}\"", "-u PYTHON_BIN " .. environment)
		os.remove(policy)
		return output
	end

	helpers.it("takes the native receiver for a launcher install without a relay", function()
		with_interpreter(0, function(python)
			helpers.assert_eq(bootstrap(python, "ERGOPTI_LAUNCHER_EXECUTABLE=/fixture/launcher"),
				ACCEPTED .. "__CHILD__ " .. python .. "\nrc=0\n")
		end)
	end)

	helpers.it("keeps opaque admission without the launcher or with an exported relay", function()
		with_interpreter(1, function(python, arguments)
			local expected = "__OPAQUE__ opaque\n" .. ACCEPTED .. "__CHILD__ unset\nrc=0\n"
			for _, environment in ipairs({ "", "ERGOPTI_LAUNCHER_EXECUTABLE=",
				"ERGOPTI_LAUNCHER_EXECUTABLE=/l https_proxy=http://r:1", "ERGOPTI_LAUNCHER_EXECUTABLE=/l HTTPS_PROXY=http://r:1",
				"ERGOPTI_LAUNCHER_EXECUTABLE=/l all_proxy=http://r:1", "ERGOPTI_LAUNCHER_EXECUTABLE=/l ALL_PROXY=http://r:1" }) do
				helpers.assert_eq(bootstrap(python, environment), expected, environment)
			end
			helpers.assert_nil(arguments(), "the receiver is never probed on an opaque route")
		end)
	end)

	helpers.it("refuses an interpreter the runtime owner did not admit", function()
		local NetworkEnv = require("ai.engine.api.network_env")
		for _, python in ipairs({ false, 7, "", "/usr/bin/python3\0x" }) do
			local prelude, why = NetworkEnv.bootstrap_prelude("TEST", python or nil)
			helpers.assert_nil(prelude, tostring(python))
			helpers.assert_eq(why, "the admitted bootstrap interpreter is missing", tostring(python))
		end
	end)
end)

return true
