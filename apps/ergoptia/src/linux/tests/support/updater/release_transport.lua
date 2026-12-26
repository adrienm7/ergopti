--- tests/support/updater/release_transport.lua

--- ==============================================================================
--- MODULE: Held Release Transport
--- DESCRIPTION:
--- A fresh updater over a transport whose every request stays open until the
--- test ends it, a storage it can read back and a log it can quote.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = helpers.load_module("tests.fakes")

local M = {}

M.VALIDATOR = '"v1"'
M.ENDPOINT = "https://etag-fixture.invalid/releases/page"

--- Operations a fetch cannot read a physical result from.
M.UNREADABLE_SHAPES = {
	{ settled_result = function() return "text" end }, { settled_result = function() error("lost") end },
	{ is_settled = function() return "yes" end }, { is_settled = function() error("lost") end },
	{ is_settled = false }, { settled_result = false }, { cancel = false }, { on_settled = false },
	{ on_settled = function() return false end }, { on_settled = function() error("no") end },
}

local function recording_logger(lines)
	local logger = {}
	for _, level in ipairs({ "trace", "debug", "info", "start", "success", "done", "warn", "error" }) do
		logger[level] = function(_, message, ...)
			lines[#lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	return logger
end

--- One operation whose settlement the test decides. shape replaces methods,
--- false drops one.
local function operation_of(request, shape)
	local operation = {
		is_settled = function() return request.settled end,
		settled_result = function() return request.result end,
		on_settled = function(_, listener) request.listener = listener; return true end,
		cancel = function() request.cancels = request.cancels + 1; return true end,
	}
	for name, value in pairs(shape or {}) do operation[name] = value or nil end
	return operation
end

--- @param setup table|nil { shape, sent = boolean, etag = saved ETag file text,
---   timer = stand-in scheduler, stored = initial storage values,
---   absent = set of paths that do not exist }
--- @return table h { manager, requests, storage, said, lines }
function M.boot(setup)
	setup = setup or {}
	local h = { requests = {}, lines = {}, storage = Fakes.storage({ initial = setup.stored or {} }), cancelled = {} }
	local real_fs = require("core.fs.adapters.file_system")
	local stubs = {
		["core.logger.engine.shim"] = recording_logger(h.lines),
		["core.fs.adapters.storage"] = h.storage,
		["core.fs.adapters.file_system"] = setmetatable({
			exists = function(path) return not (setup.absent and setup.absent[path]) end,
			read = function(path)
				if tostring(path):find("/updater_etag_", 1, true) then return setup.etag end
				if setup.defaults and tostring(path):find("updater/data/defaults.json", 1, true) then
					return setup.defaults
				end
				return real_fs.read(path)
			end,
		}, { __index = real_fs }),
	}
	stubs["core.events.timer_scheduler"] = setup.timer
	local held = {}
	for name, stub in pairs(stubs) do held[name] = package.loaded[name]; package.loaded[name] = stub end
	local previous = package.loaded["updater.engine.manager"]
	package.loaded["updater.engine.manager"] = nil
	local loaded, manager = pcall(require, "updater.engine.manager")
	h.load_error = not loaded and tostring(manager) or nil
	package.loaded["updater.engine.manager"] = previous
	for name in pairs(stubs) do package.loaded[name] = held[name] end
	if setup.may_fail and not loaded then return h end
	assert(loaded, manager)
	h.manager = manager

	manager._http_client = {
		get = function(url, headers, options, callback)
			local request = { url = url, headers = headers, options = options, callback = callback,
				settled = false, cancels = 0 }
			h.requests[#h.requests + 1] = request
			--- Ends the request with a physical result.
			function request.finish(result)
				request.result, request.settled = result, true
				if request.listener then request.listener() end
			end
			local sent = setup.sent
			if sent == nil then sent = true end
			return sent, operation_of(request, setup.shape)
		end,
		cancel = function(owner) h.cancelled[#h.cancelled + 1] = owner; return true end,
	}
	manager._file_digest = { cancel = function() return true end }

	function h.said(text)
		for _, line in ipairs(h.lines) do
			if line:find(text, 1, true) then return true end
		end
		return false
	end

	--- Starts one paged fetch; answers holds every publication.
	function h.fetch(channel)
		h.answers = {}
		h.admitted = manager._fetch_releases(channel or "main", function(body, status, err, reason, evidence)
			h.answers[#h.answers + 1] = { body = body, status = status, error = err, reason = reason,
				evidence = evidence }
		end)
		return h.answers
	end

	--- The last request made.
	function h.last() return h.requests[#h.requests] end
	return h
end

--- A release list of count entries, numbered from first.
function M.page(count, first)
	local entries = {}
	for index = 1, count do
		entries[index] = string.format('{"tag_name":"v1.0.%d","prerelease":false}', (first or 1) + index - 1)
	end
	return "[" .. table.concat(entries, ",") .. "]"
end

--- A completed 200 carrying the evidence that pairs its ETag with its body.
function M.ok(body, change)
	local result = { ok = true, status = 200, body = body, etag_receipt = { format = "curl-etag-final-v1",
		effective_url = M.ENDPOINT, validator = M.VALIDATOR, associated = true, conditional_sent = false } }
	if change then change(result) end
	return result
end

--- A completed 304 answering the stored validator.
function M.unchanged(change)
	local result = { ok = true, status = 304, body = "", error_body = "", etag_receipt = {
		format = "curl-etag-final-v1", effective_url = M.ENDPOINT, sent_validator = M.VALIDATOR,
		conditional_sent = true } }
	if change then change(result) end
	return result
end

return M
