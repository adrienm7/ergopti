--- ai/engine/ollama/install_error_messages.lua

--- ==============================================================================
--- MODULE: Managed Ollama Install Error Messages (macOS)
--- DESCRIPTION:
--- Reads _shared/ai/data/ollama_install_errors.json once and names the message
--- of a failed managed runtime install from the evidence line
--- ai/engine/ollama/managed_ollama_runtime.py prints (OLLAMA_INSTALL_FAILURE):
--- a full disk, an unreachable host and a corrupted download each show their
--- own cause, not « send the diagnostics report » (OLL-04, OLL-05). A model
--- pull that filled the disk or found no network names it too (OLL-14).
--- ==============================================================================

local M = {}
local InstallErrors = require("ai.engine.ollama.install_errors")

--- One shared data file, with plain io: the shared pure-Lua decoder reads it
--- next, as Linux does, and no value here is one hs.json would type differently.
--- @param path string
--- @return string|nil text
--- @return string|nil reason Why the file could not be opened.
local function read_text(path)
	local handle, reason = io.open(path, "rb")
	if not handle then return nil, reason end
	local text = handle:read("*a")
	handle:close()
	return text
end

--- The shared classifier; an unreadable or malformed data file raises.
--- @return table classifier
M.classifier = InstallErrors.loader(
	function(relative) return require("core.fs.engine.paths").shared(relative) end,
	read_text)

--- The locale key and class of one install failure.
--- @param evidence string The words after OLLAMA_INSTALL_FAILURE.
--- @return string key
--- @return string class
function M.for_evidence(evidence)
	local classifier = M.classifier()
	local class = classifier.classify(evidence)
	return classifier.message_key(class), class
end

-- The canonical managed-network contract, read once.
local _network_contract = nil

--- The managed-network report of the closed network fact a failed download
--- printed (OLLAMA_INSTALL_NETWORK, managed_ollama_runtime.py
--- install_network_fact), or nil without one. The worker protocol owns what
--- each fact proves (core/network/engine/managed_http_protocol.lua); the
--- report's kind says whether the network is missing, which is no fault.
--- @param fact string|nil `native:<reason>` or `curl:<exit>`.
--- @return table|nil report { cause, kind, message_key, ... }
function M.network_report(fact)
	if type(fact) ~= "string" or fact == "" then return nil end
	local receipt = require("core.network.engine.managed_http_protocol").fact_receipt(fact)
	if next(receipt) == nil then return nil end
	if not _network_contract then
		_network_contract = require("core.network.engine.failure").canonical_loader(
			function(rel) return require("core.fs.engine.paths").shared(rel) end, read_text)
	end
	return _network_contract().classify(receipt, {})
end

--- Whether the network fact of a failed download proves the network missing,
--- which is no fault (maintainer report 2026-12-18). A fact the contract
--- refuses is logged and proves nothing.
--- @param fact string|nil `native:<reason>` or `curl:<exit>`.
--- @param logger table The driver's logger.
--- @param tag string The caller's log tag.
--- @return boolean missing
function M.network_is_missing(fact, logger, tag)
	local reported, report = pcall(M.network_report, fact)
	if not reported then
		logger.error(tag, "The Ollama install network fact %s could not be classified: %s.",
			tostring(fact), tostring(report))
		return false
	end
	return type(report) == "table" and report.kind == "offline"
end

--- The locale key, presentation class and log level of a failed model pull
--- whose class has its own presentation (a full disk, OLL-14; a missing
--- network, logged at INFO since it is no fault).
--- @param pull_class string The class the pull worker printed (OLLAMA_PULL_ERROR).
--- @return string|nil key Its %s is the model tag; nil keeps the generic pull failure.
--- @return string|nil class
--- @return string|nil level "info" or "error".
function M.for_pull(pull_class)
	local class, key, level = M.classifier().pull_failure(pull_class)
	return key, class, level
end

return M
