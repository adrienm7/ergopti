--- _shared/tests/lua/core/managed_network_contract.lua

--- ==============================================================================
--- MODULE: Managed Network Failure Corpus Replay
--- DESCRIPTION:
--- Replays manually authored expectations across the Lua drivers. This tests
--- classification and capability admission, not actual proxy or TLS behavior.
--- ==============================================================================

local M = {}
local Failure = require("core.network.engine.failure")

local LABELS = {
	retry = "network.action.retry", proxy_settings = "network.action.open_proxy_settings",
	download_folder = "network.action.open_download_folder", diagnostics = "error_dialog.open_log",
}

local function copy(value)
	if type(value) ~= "table" then return value end
	local result = {}
	for key, child in pairs(value) do result[key] = copy(child) end
	return result
end

--- Registers the independent receipt corpus and refusal boundary controls.
--- @param policy table Decoded canonical managed_network.json.
--- @param corpus table Decoded independent failure_vectors.json.
--- @param helpers table The driver's test registration and assertion helpers.
function M.run(policy, corpus, helpers)
	assert(corpus.schema_version == 1 and #corpus.vectors == 64, "independent network failure inventory")
	local contract = Failure.new(policy)
	for _, vector in ipairs(corpus.vectors) do
		helpers.it("managed network receipt: " .. vector.id, function()
			local report = contract.classify(vector.receipt, vector.capabilities or {})
			helpers.assert_eq(report.cause, vector.cause, vector.id)
			helpers.assert_eq(report.message_key, "network.failure." .. vector.cause, vector.id .. " locale")
			helpers.assert_eq(#report.actions, #vector.actions, vector.id .. " action count")
			for index, action in ipairs(report.actions) do
				helpers.assert_eq(action.id, vector.actions[index], vector.id .. " action order")
				helpers.assert_eq(action.label_key, LABELS[vector.actions[index]], vector.id .. " action locale")
				for key in pairs(action) do
					helpers.assert_true(key == "id" or key == "label_key", "action must not expose raw native metadata")
				end
			end
			if vector.evidence then helpers.assert_eq(report.evidence, vector.evidence, vector.id .. " evidence") end
			if vector.kind then helpers.assert_eq(report.kind, vector.kind, vector.id .. " kind") end
			helpers.assert_eq(report.kind, contract.kind(report.cause), vector.id .. " kind of its cause")
			for key in pairs(report) do
				helpers.assert_true(key == "cause" or key == "message_key" or key == "kind" or key == "evidence"
					or key == "actions",
					"failure report must not copy URLs, stderr, paths or credentials")
			end
		end)
	end

	helpers.it("managed network click rechecks the retired retry owner", function()
		local current = { owner_alive = true, retry_available = true, diagnostics_available = true }
		helpers.assert_eq(contract.actions("unknown", current)[1].id, "retry")
		current.owner_alive = false
		local actions = contract.actions("unknown", current)
		helpers.assert_eq(#actions, 1)
		helpers.assert_eq(actions[1].id, "diagnostics")
	end)

	helpers.it("managed network policy refuses a cause without a declared kind", function()
		local malformed = copy(policy)
		malformed.causes.offline.kind = nil
		helpers.assert_eq(pcall(Failure.new, malformed), false)
		malformed = copy(policy)
		malformed.causes.offline.kind = "calm"
		helpers.assert_eq(pcall(Failure.new, malformed), false)
		malformed = copy(policy)
		malformed.kinds = nil
		helpers.assert_eq(pcall(Failure.new, malformed), false)
	end)

	helpers.it("managed network offline and timeout causes have their kinds", function()
		helpers.assert_eq(contract.kind("offline"), "offline")
		helpers.assert_eq(contract.kind("unreachable"), "offline")
		helpers.assert_eq(contract.kind("timeout"), "unavailable")
		helpers.assert_eq(contract.kind("certificate"), "error")
		helpers.assert_eq(contract.kind("unknown"), "error")
		helpers.assert_eq(pcall(contract.kind, "imaginary"), false)
	end)

	helpers.it("managed network policy refuses unknown receipt fields", function()
		local malformed = copy(policy)
		malformed.rules[1].when.typo_stage = { "file_write" }
		helpers.assert_eq(pcall(Failure.new, malformed), false)
	end)

	helpers.it("managed network policy refuses vacuous rules and unknown capabilities", function()
		local malformed = copy(policy)
		malformed.rules[1].when = {}
		helpers.assert_eq(pcall(Failure.new, malformed), false)
		malformed = copy(policy)
		malformed.actions.retry.requires = { "imaginary_owner" }
		helpers.assert_eq(pcall(Failure.new, malformed), false)
	end)

	helpers.it("managed network classifier rejects missing caller contexts", function()
		helpers.assert_eq(pcall(contract.classify, "untyped stderr", {}), false)
		helpers.assert_eq(pcall(contract.classify, {}, nil), false)
	end)

	helpers.it("managed network diagnostic preserves closed .NET statuses without new causes", function()
		local values = assert(policy.fields.dotnet_web_status, "declared .NET status field").values
		helpers.assert_eq(#values, 21, "documented .NET status enum inventory")
		for _, value in ipairs(values) do
			local report = contract.classify({ backend = "dotnet", stage = "connect",
				failure_provenance = "unknown", dotnet_web_status = value }, {})
			helpers.assert_eq(report.cause, "unknown")
			helpers.assert_eq(report.evidence, "insufficient_evidence")
		end
		local receipt = { backend = "dotnet", stage = "tls", failure_provenance = "verified",
			tls_verification = "enforced", tls_status = "untrusted_certificate", dotnet_web_status = "TrustFailure" }
		helpers.assert_eq(contract.classify(receipt, {}).cause, "certificate", "existing TLS rule remains unchanged")
		for _, value in ipairs({ "trustfailure", "PRIVATE_STATUS", 1, true, {} }) do
			receipt.dotnet_web_status = value
			local report = contract.classify(receipt, {})
			helpers.assert_eq(report.cause, "unknown", "unknown status cannot borrow a matching TLS rule")
			helpers.assert_eq(report.evidence, "invalid_receipt", "malformed declared metadata fails closed")
		end
	end)
end

--- Registers the independently authored optional-backend capability corpus.
--- @param policy table Decoded canonical managed_network.json.
--- @param corpus table Decoded independent alternative_capability_vectors.json.
--- @param helpers table The driver's test registration and assertion helpers.
function M.run_alternatives(policy, corpus, helpers)
	assert(corpus.schema_version == 1 and #corpus.vectors == 7, "independent alternative capability inventory")
	local contract = Failure.new(policy)
	for _, vector in ipairs(corpus.vectors) do
		helpers.it("managed network alternate capability: " .. vector.id, function()
			local actions = contract.actions(vector.cause, vector.capabilities)
			helpers.assert_eq(#actions, #vector.actions, vector.id .. " action count")
			for index, action in ipairs(actions) do
				helpers.assert_eq(action.id, vector.actions[index], vector.id .. " action order")
				helpers.assert_eq(action.label_key, "mlx.use_ollama", vector.id .. " action locale")
				for key in pairs(action) do
					helpers.assert_true(key == "id" or key == "label_key", "alternate action must not expose raw metadata")
				end
			end
		end)
	end
end

--- Registers the one reading of a failed transfer's receipt every caller shares.
--- @param policy table Decoded canonical managed_network.json.
--- @param helpers table The driver's test registration and assertion helpers.
function M.run_report(policy, helpers)
	local lines = {}
	local logger = { error = function(tag, message, ...) lines[#lines + 1] = tag .. ": " .. string.format(message, ...) end }
	local function report(contract, receipt) return Failure.report(contract, receipt, logger, "owner", "registry") end
	helpers.it("managed network report: a receipt gives the contract's own classification", function()
		local contract = Failure.new(policy)
		local receipt = { backend = "dotnet", stage = "tls", failure_provenance = "verified",
			tls_verification = "enforced", tls_status = "untrusted_certificate" }
		helpers.assert_eq(report(function() return contract end, receipt), contract.classify(receipt, {}))
		helpers.assert_eq(lines, {})
	end)
	helpers.it("managed network report: no receipt proves no cause and reads no policy", function()
		local function unread() error("the policy must not be read") end
		for _, receipt in ipairs({ false, "stderr text", {} }) do helpers.assert_eq(report(unread, receipt), nil) end
		helpers.assert_eq(report(unread, nil), nil)
		helpers.assert_eq(lines, {})
	end)
	helpers.it("managed network report: a refused receipt is logged once under its owner", function()
		helpers.assert_eq(report(function() error("the policy is unreadable", 0) end, { backend = "curl" }), nil)
		helpers.assert_eq(lines,
			{ "owner: The registry failure receipt could not be classified: the policy is unreadable." })
	end)
end

--- Registers both fixed corpora through the caller's existing resource owner.
--- @param read function Reads and decodes one shared resource relative path.
--- @param helpers table The driver's test registration and assertion helpers.
function M.register(read, helpers)
	local policy = read("core/network/data/managed_network.json")
	M.run(policy, read("tests/corpus/network/failure_vectors.json"), helpers)
	M.run_alternatives(policy, read("tests/corpus/network/alternative_capability_vectors.json"), helpers)
	M.run_report(policy, helpers)
end

return M
