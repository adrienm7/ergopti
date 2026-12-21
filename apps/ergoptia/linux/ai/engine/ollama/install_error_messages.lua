--- ai/engine/ollama/install_error_messages.lua

--- ==============================================================================
--- MODULE: Managed Ollama Install Error Messages (Linux)
--- DESCRIPTION:
--- Reads _shared/ai/data/ollama_install_errors.json once and names the message
--- of a failed runtime repair: an install failure shows its class's own words
--- (a full disk, an unreachable host, a corrupted download), any other repair
--- failure the generic ollama.runtime_repair_failed (OLL-04, OLL-05). A model
--- pull that filled the disk or found no network names it too (OLL-14).
--- ==============================================================================

local M = {}
local InstallErrors = require("ai.engine.ollama.install_errors")

local _classifier = nil

--- The shared classifier; an unreadable or malformed data file raises.
--- @return table classifier
function M.classifier()
	if _classifier then return _classifier end
	local path = require("core.fs.engine.paths").shared("ai/data/ollama_install_errors.json")
	if not path then error("ollama_install_errors.json is not in the shared tree", 2) end
	local data, status = require("core.text.engine.toml_codec.writer").read_classified(path)
	if status ~= "ok" or type(data) ~= "string" then
		error("ollama_install_errors.json is unreadable: " .. tostring(status), 2)
	end
	local ok, decoded = pcall(require("core.text.engine.json").decode, data)
	if not ok then error("ollama_install_errors.json is not JSON: " .. tostring(decoded), 2) end
	_classifier = InstallErrors.new(decoded)
	return _classifier
end

--- The locale key and class of one failed repair result.
--- @param result table { ok = false, error, install_failure? } from the repair controller.
--- @return string key
--- @return string|nil class nil when the repair failed outside the install.
function M.for_result(result)
	if type(result) ~= "table" or type(result.install_failure) ~= "string" then
		return "ollama.runtime_repair_failed", nil
	end
	local classifier = M.classifier()
	local class = classifier.classify(result.install_failure)
	return classifier.message_key(class), class
end

--- The locale key and class of the archive installer's own failed result,
--- before the repair controller wraps it: its closed reason and native detail
--- are the evidence, as runtime_repair.lua joins them (OLL-05).
--- @param result table { ok = false, error, detail? } of archive_installer.lua.
--- @return string key
--- @return string|nil class nil when the installer names no reason.
function M.for_installer(result)
	if type(result) ~= "table" or type(result.error) ~= "string" or result.error == "" then
		return "ollama.runtime_repair_failed", nil
	end
	local evidence = result.error
	if type(result.detail) == "string" and result.detail ~= "" then evidence = evidence .. " " .. result.detail end
	return M.for_result({ ok = false, error = result.error, install_failure = evidence })
end

-- The canonical managed-network contract, read once.
local _network_contract = nil

--- The managed-network report of a failed install's typed transfer receipt
--- (curl's, threaded by archive_installer.lua), or nil without one: its kind
--- says whether the network is missing, which is no fault (maintainer report
--- 2026-12-18). Never read from the evidence text.
--- @param result table A failed install or repair result.
--- @return table|nil report { cause, kind, message_key, ... }
function M.network_report(result)
	local receipt = type(result) == "table" and result.failure_receipt or nil
	if type(receipt) ~= "table" or next(receipt) == nil then return nil end
	if not _network_contract then
		local Paths = require("core.fs.engine.paths")
		_network_contract = require("core.network.engine.failure").canonical_loader(
			function(rel) return Paths.shared(rel) end,
			function(path) return require("core.fs.adapters.file_system").read(path) end)
	end
	return _network_contract().classify(receipt, {})
end

--- The locale key, presentation class and log level of a failed model pull
--- whose class has its own presentation (a full disk, OLL-14; a missing
--- network, logged at INFO since it is no fault).
--- @param pull_class string A class of _shared/ai/data/ollama_pull_errors.json.
--- @return string|nil key Its %s is the model tag; nil keeps the generic pull failure.
--- @return string|nil class
--- @return string|nil level "info" or "error".
function M.for_pull(pull_class)
	local class, key, level = M.classifier().pull_failure(pull_class)
	return key, class, level
end

return M
