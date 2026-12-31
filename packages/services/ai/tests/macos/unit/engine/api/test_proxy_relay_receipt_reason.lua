--- tests/unit/ai/engine/api/test_proxy_relay_receipt_reason.lua

--- ==============================================================================
--- MODULE: Proxy Sign-In Receipt Location And Reading
--- DESCRIPTION:
--- The receipt lives in the user's own cache, its reason is read with or without
--- one newline, and a receipt or contract that cannot be read is still a refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Receipt = require("ai.engine.api.proxy_relay_receipt")
local AppDirs = require("core.fs._generated.app_dirs")

local function with_home(value, callback)
	local getenv = os.getenv
	os.getenv = function(name)
		if name == "HOME" then return value end
		return getenv(name)
	end
	local ok, err = pcall(callback)
	os.getenv = getenv
	if not ok then error(err, 0) end
end

local function with_receipt(contents, callback)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	file:write(contents)
	file:close()
	Receipt._set_path(path)
	local ok, err = pcall(callback, path)
	Receipt._set_path(nil)
	os.remove(path)
	if not ok then error(err, 0) end
end

local function with_loaded(name, double, callback)
	local saved = package.loaded[name]
	package.loaded[name] = double
	local ok, err = pcall(callback)
	package.loaded[name] = saved
	if not ok then error(err, 0) end
end

helpers.describe("proxy sign-in receipt location", function()
	helpers.it("is under the user's caches", function()
		Receipt._set_path(nil)
		with_home("/Users/fixture", function()
			helpers.assert_eq(Receipt.path(),
				"/Users/fixture/" .. AppDirs.macos.cache_relative .. "/proxy_relay_refusal")
		end)
	end)

	helpers.it("does not exist without a home folder, and then nothing is refused", function()
		Receipt._set_path(nil)
		for _, home in ipairs({ "", false }) do
			with_home(home or nil, function()
				helpers.assert_nil(Receipt.path())
				helpers.assert_nil(Receipt.reason())
				local key, reason = Receipt.pull_refusal()
				helpers.assert_nil(key)
				helpers.assert_nil(reason)
			end)
		end
	end)
end)

helpers.describe("proxy sign-in receipt reading", function()
	helpers.it("reads a closed reason without its newline", function()
		with_receipt("upstream_timeout", function()
			helpers.assert_eq(Receipt.reason(), "upstream_timeout")
		end)
	end)

	helpers.it("refuses a reason followed by more than one newline", function()
		for _, contents in ipairs({ "sign_in_rejected\n\n", "sign_in_rejected extra\n", " sign_in_rejected\n" }) do
			with_receipt(contents, function()
				helpers.assert_eq(Receipt.reason(), "relay_unavailable", contents)
			end)
		end
	end)

	helpers.it("reports the refusal when a folder stands in the receipt's place, and logs no path itself", function()
		local folder = os.tmpname()
		os.remove(folder)
		assert(os.execute("mkdir '" .. folder .. "'"))
		local Logger = require("core.logger.engine.logger")
		local log, errors = Logger.error, 0
		Logger.error = function() errors = errors + 1 end
		Receipt._set_path(folder)
		local ok, reason = pcall(Receipt.reason)
		Receipt._set_path(nil)
		Logger.error = log
		os.remove(folder)
		helpers.assert_eq({ ok, reason, errors }, { true, "relay_unavailable", 0 })
	end)

	helpers.it("reports the refusal when the receipt cannot be read", function()
		local FileSystem = require("core.fs.adapters.file_system")
		local read = FileSystem.read_with_status
		for label, double in pairs({
			status = function() return "sign_in_rejected", "error" end,
			raised = function() error("read refused") end,
			absent_bytes = function() return nil, "ok" end,
		}) do
			with_receipt("sign_in_rejected\n", function()
				FileSystem.read_with_status = double
				local ok, reason = pcall(Receipt.reason)
				FileSystem.read_with_status = read
				helpers.assert_true(ok, label)
				helpers.assert_eq(reason, "relay_unavailable", label)
			end)
		end
	end)

	helpers.it("still names a refusal when the relay contract cannot be used", function()
		with_receipt("sign_in_rejected\n", function()
			with_loaded("ai.engine.api.network_env", {
				proxy_auth_relay = function() return nil, "the relay contract is unreadable" end,
			}, function()
				local key, reason = Receipt.pull_refusal()
				helpers.assert_eq(key, "network.relay.failed")
				helpers.assert_eq(reason, "relay_unavailable")
			end)
		end)
	end)
end)

return true
