--- tests/unit/ai/engine/api/test_opaque_network_admission_policy.lua

--- ==============================================================================
--- MODULE: Opaque Admission Shared Policy Reading
--- DESCRIPTION:
--- The PAC fallback stages and the failure report come from the shared policy
--- files, read once, and an unusable file fails instead of naming no stage.
--- ==============================================================================

local helpers = require("tests.helpers")

local MARKER = "__ERGOPTI_PAC_DIRECT_FALLBACK_V1__:"
local DOUBLED = { "core.fs.engine.paths", "core.fs.adapters.file_system", "ai.engine.api.opaque_network_admission" }

--- A fresh module over a doubled shared-policy reader.
--- @param path string|nil What the path resolver answers.
--- @param bytes string|nil What the file reader answers.
--- @param callback function fn(Admission, reads)
local function with_policy(path, bytes, callback)
	local saved = {}
	for _, name in ipairs(DOUBLED) do saved[name] = package.loaded[name] end
	local reads = {}
	package.loaded["core.fs.engine.paths"] = { shared = function(relative)
		reads[#reads + 1] = relative
		return path
	end }
	package.loaded["core.fs.adapters.file_system"] = { read = function(asked)
		helpers.assert_eq(asked, path)
		return bytes
	end }
	package.loaded["ai.engine.api.opaque_network_admission"] = nil
	local ok, err = pcall(function() callback(require("ai.engine.api.opaque_network_admission"), reads) end)
	for _, name in ipairs(DOUBLED) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

local function fails_with(message, callback)
	local ok, err = pcall(callback)
	helpers.assert_true(not ok, "expected a failure: " .. message)
	helpers.assert_true(tostring(err):find(message, 1, true) ~= nil, tostring(err))
end

local function stages(list)
	return '{"pac_unavailable_fallback":{"stages":' .. list .. "}}"
end

helpers.describe("opaque admission PAC stages", function()
	helpers.it("reads the listed stages once, from the proxy policy", function()
		with_policy("/fixture/policy.json", stages('["native_alpha","native_b_c"]'), function(Admission, reads)
			helpers.assert_eq(Admission.is_pac_fallback_stage("native_alpha"), true)
			helpers.assert_eq(Admission.is_pac_fallback_stage("native_b_c"), true)
			helpers.assert_eq(Admission.is_pac_fallback_stage("native_other"), false)
			helpers.assert_eq(Admission.is_pac_fallback_stage(7), false)
			helpers.assert_eq(#reads, 1)
			helpers.assert_eq(reads[1], "core/network/data/proxy_policy.json")
		end)
	end)

	helpers.it("fails on an unresolved, unreadable or invalid stage list", function()
		with_policy(nil, "", function(Admission)
			fails_with("the shared proxy policy path is unavailable", Admission.pac_fallback_stages)
		end)
		with_policy("/fixture", nil, function(Admission)
			fails_with("the shared proxy policy is unreadable", Admission.pac_fallback_stages)
		end)
		for _, bytes in ipairs({ "3", "{}", '{"pac_unavailable_fallback":1}', stages("[]"), stages('"native_a"') }) do
			with_policy("/fixture", bytes, function(Admission)
				fails_with("the shared proxy policy names no PAC fallback stage", Admission.pac_fallback_stages)
			end)
		end
		for _, list in ipairs({ '["native_a",7]', '["other_a"]', '["native_A"]', '["native_a b"]', '["xnative_a"]',
			'["native_"]' }) do
			with_policy("/fixture", stages(list), function(Admission)
				fails_with("invalid PAC fallback stage", Admission.pac_fallback_stages)
				fails_with("invalid PAC fallback stage", Admission.pac_fallback_stages)
			end)
		end
	end)

	helpers.it("reads the stage only directly after a marker, up to its first other byte", function()
		local Admission = require("ai.engine.api.opaque_network_admission")
		helpers.assert_eq(Admission.pac_fallback_stage(MARKER .. "native_pac_download) later"), "native_pac_download")
		helpers.assert_nil(Admission.pac_fallback_stage(MARKER .. " native_pac_download"))
		helpers.assert_nil(Admission.pac_fallback_stage(42))
	end)
end)

helpers.describe("opaque admission failure report", function()
	local receipt = { stage = "proxy_resolve", proxy_resolution_status = "unavailable", failure_provenance = "verified" }

	helpers.it("classifies with the managed network policy and the caller's capabilities", function()
		local Admission = require("ai.engine.api.opaque_network_admission")
		local none = Admission.report(receipt, {})
		helpers.assert_eq(none.cause, "proxy")
		helpers.assert_eq(none.message_key, "network.failure.proxy")
		helpers.assert_eq(#none.actions, 0)
		local file = assert(io.open(helpers.shared("core/network/data/managed_network.json"), "rb"))
		local policy = require("core.text.engine.json").decode(file:read("*a"))
		file:close()
		local all = {}
		for _, name in ipairs(policy.capabilities) do all[name] = true end
		helpers.assert_eq(#Admission.report(receipt, all).actions, #policy.causes.proxy.actions)
	end)

	helpers.it("reads the managed network policy once and fails when it cannot", function()
		local file = assert(io.open(helpers.shared("core/network/data/managed_network.json"), "rb"))
		local bytes = file:read("*a")
		file:close()
		with_policy("/fixture/managed.json", bytes, function(Admission, reads)
			Admission.report(receipt, {})
			helpers.assert_eq(Admission.report(receipt, {}).cause, "proxy")
			helpers.assert_eq(#reads, 1)
			helpers.assert_eq(reads[1], "core/network/data/managed_network.json")
		end)
		with_policy(nil, bytes, function(Admission)
			fails_with("the shared managed network policy path is unavailable",
				function() Admission.report(receipt, {}) end)
		end)
		with_policy("/fixture", nil, function(Admission)
			fails_with("the shared managed network policy is unreadable", function() Admission.report(receipt, {}) end)
		end)
	end)
end)

return true
