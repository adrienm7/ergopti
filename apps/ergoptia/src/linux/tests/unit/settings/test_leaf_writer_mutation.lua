--- tests/unit/settings/test_leaf_writer_mutation.lua

--- ==============================================================================
--- MODULE: Leaf Writer Details
--- DESCRIPTION:
--- One leaf goes through the real manifest and the real conditional writer:
--- the file's exact bytes, the answer and the owner's log line, for a commit, a
--- return to the default, a source changed meanwhile and an unreadable source.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.settings.module_doubles")

local LEAF = "script.log_level"
-- The manifest logs its own load; it happens here, outside the recorded lines.
assert(require("menu.engine.manifest_reader").find_entry_by_path(LEAF), "the manifest declares the leaf")

--- Reads one file's exact bytes.
--- @param path string
--- @return string|nil content
local function read_bytes(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Writes one file's exact bytes.
--- @param path string
--- @param content string
local function write_bytes(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
end

--- Runs body with a private config.toml holding `content`.
--- @param content string Initial bytes.
--- @param body function Receives (module, path, logger).
local function with_writer(content, body)
	local path, logger = os.tmpname(), Doubles.logger()
	write_bytes(path, content)
	local ok, failure = pcall(Doubles.with, {
		["core.logger.engine.shim"] = logger,
		["settings.engine.paths"] = { config = function(name)
			helpers.assert_eq(name, "config.toml")
			return path
		end },
		["settings.engine.leaf_writer"] = false,
	}, function() body(require("settings.engine.leaf_writer"), path, logger) end)
	os.remove(path)
	if not ok then error(failure, 0) end
end

helpers.describe("leaf writer details", function()
	helpers.it("writes the leaf against the content its owner read", function()
		with_writer('[other]\nkeep = 1\n', function(Leaf, path, logger)
			helpers.assert_eq(Leaf.write(LEAF, "DEBUG", function()
				return {}, { status = "ok", content = '[other]\nkeep = 1\n' }
			end, "owner.tag"), true)
			local document = require("core.text.engine.toml_codec").decode(read_bytes(path))
			helpers.assert_eq(document, { other = { keep = 1 }, script = { log_level = "DEBUG" } })
			-- The writer logs its own commit first.
			helpers.assert_eq(logger.lines[#logger.lines], "info owner.tag: script.log_level updated.")
		end)
	end)

	helpers.it("removes a leaf set back to its default", function()
		local source = '[script]\nlog_level = "DEBUG"\n[other]\nkeep = 1\n'
		with_writer(source, function(Leaf, path)
			helpers.assert_eq(Leaf.write(LEAF, "INFO", function() return {}, { status = "ok", content = source } end, "owner.tag"), true)
			local document = require("core.text.engine.toml_codec").decode(read_bytes(path))
			helpers.assert_eq(document.script == nil or document.script.log_level == nil, true)
			helpers.assert_eq(document.other, { keep = 1 })
		end)
	end)

	helpers.it("never overwrites an edit another writer made meanwhile", function()
		with_writer('[other]\nkeep = 2\n', function(Leaf, path, logger)
			helpers.assert_eq(Leaf.write(LEAF, "DEBUG", function()
				return {}, { status = "ok", content = '[other]\nkeep = 1\n' }
			end, "owner.tag"), false)
			helpers.assert_eq(read_bytes(path), '[other]\nkeep = 2\n')
			local _, detail = require("core.text.engine.toml_codec.writer").batch_write(path,
				{ require("menu.engine.manifest_reader").sparse_operation(LEAF, "DEBUG") }, nil,
				{ status = "ok", content = '[other]\nkeep = 1\n' })
			helpers.assert_type(detail, "string")
			helpers.assert_eq(logger.lines, { "error owner.tag: script.log_level was not persisted: " .. detail .. "." })
		end)
	end)

	helpers.it("reports the reason of an unreadable source and leaves the file alone", function()
		with_writer("keep = 1\n", function(Leaf, path, logger)
			helpers.assert_eq(Leaf.write(LEAF, "DEBUG", function() error("config.toml is malformed", 0) end, "owner.tag"), false)
			helpers.assert_eq(read_bytes(path), "keep = 1\n")
			helpers.assert_eq(logger.lines, { "error owner.tag: script.log_level was not persisted: config.toml is malformed." })
		end)
	end)
end)
