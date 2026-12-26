--- tests/support/keyboard/engine/rule_removal_fixture.lua

--- ==============================================================================
--- MODULE: Rule Removal Fixture
--- DESCRIPTION:
--- Loads keyboard/adapters/runtime/managed_rule_removal.lua over an in-memory
--- karabiner.json, the real JSON codec and a logger that keeps every line, so a
--- test can state what the module answered, what it wrote and what it said.
--- ==============================================================================

local helpers       = require("tests.helpers")
local LeaseContract = require("keyboard.adapters.karabiner.lease_contract")

local M = {}

--- The karabiner.json every fixture run works on.
M.PATH = "/ergopti-test/karabiner/karabiner.json"

M.TOKEN = "0123456789abcdef0123456789abcdef"

--- The owner's name as the ownership marker and the log lines spell it.
M.OWNER = LeaseContract.MANAGED_TAG_LABEL:match("^%S+")

--- The description of a rule Ergopti owns.
M.MANAGED_DESCRIPTION = LeaseContract.managed_description_prefix(M.TOKEN, "normal") .. "Caps"

--- One rule Ergopti owns, and one the user wrote.
M.MANAGED = '{"description":"' .. M.MANAGED_DESCRIPTION .. '","manipulators":[]}'
M.PERSONAL = '{ "description" : "Mine", "manipulators":[ 1.50 ] }'

local OWNED_MODULES = {
	"core.fs.adapters.file_system",
	"core.fs.adapters.json_codec",
	"core.logger.engine.logger",
	"keyboard.adapters.karabiner.lease_contract",
	"keyboard.adapters.runtime.managed_rule_removal",
	"keyboard.engine.runtime.generator",
}

local LOG_VARIANTS = {
	"debug", "trace", "done", "info", "start", "success", "warn", "error", "evidence",
}

-- The codec's own error line repeats the refusal the removal already gives.
local CODEC_TAG = "core.fs.adapters.json_codec"

--- Builds a logger double that keeps each formatted line of the removal.
--- @param lines table Receives "variant [tag] text" rows.
--- @return table logger
local function recording_logger(lines)
	local logger = helpers.make_logger_stub()
	for _, variant in ipairs(LOG_VARIANTS) do
		logger[variant] = function(tag, message, ...)
			if tag == CODEC_TAG then return end
			lines[#lines + 1] = string.format("%s [%s] %s", variant, tostring(tag),
				string.format(message, ...))
		end
	end
	return logger
end

--- Builds the in-memory file system over env.files.
--- @param env table Fixture environment.
--- @param options table Replacement answers: read, create, read_back, write.
--- @return table file_system
local function memory_file_system(env, options)
	local fs = {}
	function fs.read_with_status(path)
		if env.files[path] == nil then return nil, "absent" end
		if options.read_back and path ~= M.PATH then return options.read_back(env.files[path]) end
		return env.files[path], "ok"
	end
	function fs.read_optional(path)
		env.reads[#env.reads + 1] = path
		if options.read then return options.read() end
		return fs.read_with_status(path)
	end
	function fs.create_if_absent(path, content)
		env.creates[#env.creates + 1] = path
		if options.create then return options.create() end
		if env.files[path] ~= nil then return false, "exists" end
		env.files[path] = content
		return true, "created"
	end
	function fs.write_if_unchanged(path, content, expected_source)
		env.writes[#env.writes + 1] = { path = path, expected = expected_source }
		if options.write then return options.write() end
		env.files[path] = content
		return true
	end
	return fs
end

--- Runs a callback over a freshly loaded remover.
--- @param options table content (string|nil), read, create, read_back, write (functions
---   answering in place of the file system), decode (function fn(text, real)),
---   classify (function answering for the generator's classification).
--- @param run function fn(env); env holds Removal, files, reads, creates, writes, lines.
function M.with_removal(options, run)
	helpers.with_stub_scope(OWNED_MODULES, function()
		local env = { files = { [M.PATH] = options.content }, reads = {}, creates = {}, writes = {}, lines = {} }
		package.loaded["core.logger.engine.logger"] = recording_logger(env.lines)
		package.loaded["core.fs.adapters.file_system"] = memory_file_system(env, options)
		if options.classify then
			package.loaded["keyboard.engine.runtime.generator"] = {
				find_legacy_signature_conflicts = options.classify,
			}
		end
		env.Removal = helpers.load_with_stubs("keyboard.adapters.runtime.managed_rule_removal")
		if options.decode then
			local real = hs.json.decode
			hs.json.decode = function(text) return options.decode(text, real) end
		end
		run(env)
	end)
end

--- Wraps rule texts in a one-profile karabiner.json.
--- @param rules string Text between the brackets of the rules array.
--- @param before string|nil Members written before the profiles member.
--- @return string document
function M.document(rules, before)
	return "{" .. (before or "") .. '"profiles":[{"complex_modifications":{"rules":[' .. rules .. "]}}]}"
end

--- Runs the removal on a file that must be refused and checks it was not touched.
--- @param content string File content.
--- @param options table|nil Further with_removal options.
--- @return string detail The refusal.
function M.refusal(content, options)
	local detail
	local merged = { content = content }
	for key, value in pairs(options or {}) do merged[key] = value end
	M.with_removal(merged, function(env)
		local ok, reason, removed = env.Removal.remove_managed_rules(M.PATH)
		helpers.assert_eq(ok, false, "must be refused: " .. content:sub(1, 80))
		helpers.assert_eq(removed, 0)
		helpers.assert_eq(#env.writes, 0, "a refused file is never written")
		helpers.assert_eq(env.files[M.PATH], content)
		detail = reason
	end)
	return detail
end

--- Runs the removal on a file that must be accepted.
--- @param content string File content.
--- @param expected string Exact file content afterwards.
--- @param count integer Rules removed.
--- @param options table|nil Further with_removal options.
function M.accept(content, expected, count, options)
	local merged = { content = content }
	for key, value in pairs(options or {}) do merged[key] = value end
	M.with_removal(merged, function(env)
		local ok, detail, removed = env.Removal.remove_managed_rules(M.PATH)
		helpers.assert_eq(ok, true, content:sub(1, 80) .. ": " .. tostring(detail))
		helpers.assert_eq(detail, count > 0 and "removed" or "unchanged")
		helpers.assert_eq(removed, count)
		helpers.assert_eq(#env.writes, count > 0 and 1 or 0)
		helpers.assert_eq(env.files[M.PATH], expected)
	end)
end

return M
