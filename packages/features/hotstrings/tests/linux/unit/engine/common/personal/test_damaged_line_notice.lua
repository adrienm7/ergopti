--- tests/unit/hotstrings/engine/common/personal/test_damaged_line_notice.lua

--- ==============================================================================
--- MODULE: The User Is Told a Line Was Left Out (Linux)
--- DESCRIPTION:
--- A damaged line used to be left out with a log line only. The loader now sends
--- one desktop notice naming the file and the line number, never its text, and
--- does not repeat it while the same lines stay damaged.
--- ==============================================================================

local helpers = require("tests.helpers")

local NOTIFIER = "platform.focus.application_notifier"
local I18N = "core.i18n.engine.i18n"
local RELOADED = { "hotstrings.engine.loader", "hotstrings.engine.catalogue.readable_source", "hotstrings.engine.catalogue.damaged_files" }
local KEY = "dialog.hotstrings.lines_left_out"

local function source(middle)
	return table.concat({ "[_meta]", 'sections_order = ["a"]', "[[a]]",
		'"zzfirst" = { output = "y" }', middle, '"zzlast" = { output = "y" }', "" }, "\n")
end

local DAMAGED = source('"secretword" = "bad \\q"')

local function write(path, content)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(content))
	assert(handle:close())
end

--- Runs `body(load, sent)` on a temporary personal file, notices kept in `sent`.
local function with_loader(body)
	local directory = os.tmpname()
	os.remove(directory)
	assert(os.execute("mkdir -p '" .. directory .. "'"))
	local path = directory .. "/personal_hotstrings.toml"
	local sent, previous = {}, {}
	for _, module in ipairs({ NOTIFIER, I18N, RELOADED[1], RELOADED[2], RELOADED[3] }) do
		previous[module], package.loaded[module] = package.loaded[module], nil
	end
	package.loaded[NOTIFIER] = { send = function(text) sent[#sent + 1] = text; return true end }
	package.loaded[I18N] = { get = function(key) return key .. "|{1}|{2}" end }
	local ok, problem = pcall(function()
		local Loader = require("hotstrings.engine.loader")
		body(function(content)
			write(path, content)
			return Loader.load_catalogue({ path })
		end, sent)
	end)
	for _, module in ipairs({ NOTIFIER, I18N, RELOADED[1], RELOADED[2], RELOADED[3] }) do package.loaded[module] = previous[module] end
	os.remove(path)
	os.remove(directory)
	if not ok then error(problem, 0) end
end

helpers.describe("personal file at load: the notice (personal-damaged-line-notice)", function()
	helpers.it("names the file and the line, once while it stays damaged", function()
		with_loader(function(load, sent)
			load(DAMAGED)
			load(DAMAGED)
			helpers.assert_eq(#sent, 1, "one notice for the same damaged lines")
			helpers.assert_eq(sent[1], KEY .. "|personal_hotstrings.toml|5")
		end)
	end)

	helpers.it("tells again after the file was repaired and damaged anew", function()
		with_loader(function(load, sent)
			load(DAMAGED)
			load(source("# repaired"))
			helpers.assert_eq(#sent, 1, "a repaired file says nothing")
			load(DAMAGED)
			helpers.assert_eq(#sent, 2)
		end)
	end)
end)
