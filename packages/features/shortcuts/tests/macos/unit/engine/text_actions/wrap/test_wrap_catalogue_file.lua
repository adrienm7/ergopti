--- tests/unit/shortcuts/engine/text_actions/wrap/test_wrap_catalogue_file.lua

--- ==============================================================================
--- MODULE: Wrap Catalogue File
--- DESCRIPTION:
--- The shared catalogue file is read with or without a byte order mark, closed
--- afterwards, and anything unusable leaves the emergency pairs.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local PATH = "/catalogue/wrap_symbols.json"
local CATALOGUE = '{"groups":[{"i18n":"k","default_enabled":true,'
	.. '"pairs":[{"left":"«","right":"»"}]}]}'

--- Loads the module over a catalogue file holding `content`.
--- @param content string|nil What a read returns.
--- @param check function Receives the world and the open and close counts.
local function with_catalogue(content, check)
	local real_open = io.open
	local files = { opened = 0, closed = 0 }
	io.open = function(path, mode)
		if path ~= PATH then return real_open(path, mode) end
		files.opened = files.opened + 1
		return {
			read = function() return content end,
			close = function() files.closed = files.closed + 1 end,
		}
	end
	local ok, failure = pcall(World.run, { shared_path = PATH }, function(w) check(w, files) end)
	io.open = real_open
	if not ok then error(failure, 0) end
end

helpers.describe("wrap catalogue file", function()
	helpers.it("reads the shipped pairs behind a byte order mark and closes the file", function()
		for _, content in ipairs({ CATALOGUE, "\239\187\191" .. CATALOGUE }) do
			with_catalogue(content, function(w, files)
				helpers.assert_not_nil(w.text.DEFAULT_WRAP_PAIRS["«"])
				helpers.assert_nil(w.text.DEFAULT_WRAP_PAIRS["("])
				helpers.assert_true(files.opened > 0)
				helpers.assert_eq(files.closed, files.opened)
			end)
		end
	end)

	helpers.it("falls back to the emergency pairs on an unusable file", function()
		for _, content in ipairs({ false, "", "not json", "5", "{}", '{"groups":5}', '{"groups":[]}' }) do
			with_catalogue(content or nil, function(w)
				helpers.assert_not_nil(w.text.DEFAULT_WRAP_PAIRS["("], tostring(content))
			end)
		end
	end)
end)

helpers.describe("wrap catalogue file: the decoder", function()
	helpers.it("is handed the document without its byte order mark", function()
		local codec = require("core.fs.adapters.json_codec")
		local real_decode, seen = codec.decode, {}
		codec.decode = function(document)
			seen[#seen + 1] = document
			return real_decode(document)
		end
		local ok, failure = pcall(with_catalogue, "\239\187\191" .. CATALOGUE, function() end)
		codec.decode = real_decode
		if not ok then error(failure, 0) end
		helpers.assert_true(#seen > 0)
		helpers.assert_eq(seen[#seen], CATALOGUE)
	end)
end)
