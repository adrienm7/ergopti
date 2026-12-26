--- tests/unit/core/network/adapters/system_proxy/test_system_proxy_receipts.lua

--- ==============================================================================
--- MODULE: System Proxy Lookup, the Receipt It Admits
--- DESCRIPTION:
--- The lookup child answers with one JSON receipt. These cases pin what
--- core/network/adapters/system_proxy.lua admits from it, field by field and at
--- each bound, and that anything else becomes one closed refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Ports = require("tests.support.core.network.proxy_lookup_ports")

local INVALID = { ok = false, error = "proxy-receipt-invalid" }
local IMAGE = "/runtime/bin/curl"

--- Asserts that each receipt is refused whole.
local function refused(receipts, label)
	for index, receipt in ipairs(receipts) do helpers.assert_eq(Ports.answer(receipt), INVALID, label .. " " .. index) end
end

--- A numeric identity of the observed curl image.
local function identity(overrides)
	local value = { device = 1, inode = 2, size = 3, mtime_sec = 4, mtime_nsec = 5, ctime_sec = 6, ctime_nsec = 7 }
	for key, field in pairs(overrides or {}) do value[key] = field or nil end
	return value
end

--- The capabilities of a curl that can report the proxy it used.
local function capabilities(overrides)
	local value = { proxy_used = true, version = "8.7.0", executable = IMAGE, executable_observation = "owned-child",
		executable_identity = identity() }
	for key, field in pairs(overrides or {}) do if field == false and key ~= "proxy_used" then value[key] = nil else value[key] = field end end
	return value
end

--- The capabilities published for a receipt carrying the given ones.
local function published(value)
	return Ports.answer(Ports.selection({ curl_capabilities = value })).curl_capabilities
end

helpers.describe("system proxy receipts: the selection", function()
	helpers.it("(proxy-receipts) publishes an admitted selection and a closed refusal unchanged", function()
		helpers.assert_eq(Ports.answer(Ports.selection()), Ports.selection())
		helpers.assert_eq(Ports.answer({ ok = false, error = "proxy-native-failed", backend = "x" }),
			{ ok = false, error = "proxy-native-failed", backend = "x" })
		local many, backend = {}, "_" .. string.rep("b", 127)
		for index = 1, 128 do many[index] = "direct://" end
		helpers.assert_eq(#Ports.answer(Ports.selection({ proxies = many, backend = backend })).proxies, 128)
	end)

	helpers.it("(proxy-receipts) reports a failed child whatever it printed", function()
		for _, status in ipairs({ { 1, 0 }, { 0, 9 } }) do
			helpers.assert_eq(Ports.answer(Ports.selection(), status[1], status[2]), { ok = false, error = "proxy-child-failed" })
		end
	end)

	helpers.it("(proxy-receipts) refuses a packet that is no receipt", function()
		refused({ "not json", "7", "", "{}", { ok = "true" }, { ok = false }, { ok = false, error = 7 }, { ok = false, error = "PRIVATE" },
			{ ok = false, error = "proxy-x y" }, { ok = false, error = "a proxy-x-y" } }, "packet")
	end)

	helpers.it("(proxy-receipts) refuses a selection outside its shape", function()
		local over = {}
		for index = 1, 129 do over[index] = "direct://" end
		local cases = { Ports.selection(), Ports.selection(), Ports.selection(), Ports.selection() }
		cases[1].proxies, cases[2].acknowledgement, cases[3].failure_provenance, cases[4].backend = nil, nil, nil, nil
		for _, override in ipairs({ { proxies = {} }, { proxies = "direct://" }, { proxies = over }, { acknowledgement = "x" },
			{ failure_provenance = "x" }, { backend = 7 }, { backend = "" }, { backend = "1x" }, { backend = "a b" },
			{ backend = "_" .. string.rep("b", 128) }, { proxies = { 7 } }, { proxies = { "" } }, { proxies = { "a", "b\r" } },
			{ proxies = { "a\nb" } }, { proxies = { "a\0" } }, { proxies = { key = "a" } } }) do cases[#cases + 1] = Ports.selection(override) end
		cases[#cases + 1] = Json.encode(Ports.selection()):gsub('"direct://"', 'null,"direct://"')
		refused(cases, "selection")
	end)

	helpers.it("(proxy-receipts) admits the undownloaded PAC stage beside DIRECT alone", function()
		local direct = Ports.selection({ proxies = { "direct://" }, pac_unavailable = "native_pac_download" })
		helpers.assert_eq(Ports.answer(direct), direct)
		refused({ Ports.selection({ proxies = { "direct://" }, pac_unavailable = "other" }),
			Ports.selection({ proxies = { "http://a:1" }, pac_unavailable = "native_pac_download" }),
			Ports.selection({ proxies = { "direct://", "direct://" }, pac_unavailable = "native_pac_download" }) }, "stage")
	end)
end)

helpers.describe("system proxy receipts: the curl capabilities", function()
	helpers.it("(proxy-receipts) admits proxy_used for an identified curl from 8.7 only", function()
		helpers.assert_eq(published(capabilities()), capabilities())
		local cases = {
			{ { version = "8.7.0" }, true }, { { version = "8.10.1" }, true }, { { version = "9.0.0" }, true }, { { version = "8.6.99" }, false },
			{ { version = "7.99.0" }, false }, { { version = false }, false }, { { proxy_used = false }, false }, { { executable_identity = false }, false },
			{ { executable = false }, false }, { { executable = false, executable_observation = false, executable_identity = false }, false },
		}
		for index, case in ipairs(cases) do helpers.assert_eq(published(capabilities(case[1])).proxy_used, case[2], "case " .. index) end
		helpers.assert_eq(published({ proxy_used = false }), { proxy_used = false })
	end)

	helpers.it("(proxy-receipts) admits an exact identity instead of the numeric one", function()
		local exact = { format = "linux-fdinfo-v1", inode_decimal = "18446744073709551615", device = 1, size = 3, mtime_sec = 4,
			mtime_nsec = 5, ctime_sec = 6, ctime_nsec = 7 }
		local value = published(capabilities({ executable_identity = false, executable_identity_exact = exact }))
		helpers.assert_eq(value.proxy_used, true)
		helpers.assert_eq(value.executable_identity_exact, exact)
		local broken = {}
		for key, field in pairs(exact) do broken[key] = field end
		broken.inode_decimal = "01"
		refused({ Ports.selection({ curl_capabilities = capabilities({ executable_identity_exact = exact }) }),
			Ports.selection({ curl_capabilities = capabilities({ executable_identity = false, executable_identity_exact = broken }) }) }, "exact")
	end)

	helpers.it("(proxy-receipts) admits each capability at its bound", function()
		local version, path = "8.8." .. string.rep("1", 28), "/" .. string.rep("d", 4090) .. "/curl"
		helpers.assert_eq({ #version, #path }, { 32, 4096 })
		helpers.assert_eq(published(capabilities({ version = version, executable = path })).executable, path)
		local widest = identity({ device = 9007199254740991, inode = 0, mtime_nsec = 999999999, ctime_nsec = 999999999 })
		helpers.assert_eq(published(capabilities({ executable_identity = widest })).executable_identity, widest)
	end)

	helpers.it("(proxy-receipts) refuses a capability outside its shape", function()
		local cases = { Ports.selection({ curl_capabilities = "none" }) }
		for _, override in ipairs({ { proxy_used = 1 }, { version = 8 }, { version = "8.8." .. string.rep("1", 29) }, { version = "8.7" },
			{ version = "v8.7.0" }, { version = "8.7.0-dev" }, { executable = 7 }, { executable = "/" .. string.rep("d", 4091) .. "/curl" },
			{ executable = "bin/curl" }, { executable = "/usr/bin/wget" }, { executable = "/a\r/curl" }, { executable = "/a\n/curl" },
			{ executable = "/a\0/curl" }, { executable_observation = "guess" }, { executable_observation = false },
			{ executable_identity = "none" }, { executable_identity = identity({ size = false }) }, { executable_identity = identity({ extra = 1 }) },
			{ executable_identity = identity({ size = false, extra = 1 }) }, { executable_identity = identity({ size = "3" }) },
			{ executable_identity = identity({ size = -1 }) }, { executable_identity = identity({ size = 1.5 }) },
			{ executable_identity = identity({ device = 9007199254740992 }) }, { executable_identity = identity({ mtime_nsec = 1000000000 }) },
			{ executable_identity = identity({ ctime_nsec = 1000000000 }) } }) do
			cases[#cases + 1] = Ports.selection({ curl_capabilities = capabilities(override) })
		end
		refused(cases, "capability")
	end)
end)

return helpers
