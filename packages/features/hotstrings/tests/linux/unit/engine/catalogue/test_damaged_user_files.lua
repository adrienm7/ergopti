--- tests/unit/hotstrings/engine/catalogue/test_damaged_user_files.lua

--- ==============================================================================
--- MODULE: A Damaged Line in Any File of the User's Own (Linux)
--- DESCRIPTION:
--- One damaged line of an additional personal file, of the user's copy of a
--- shipped category or of an extension cost every hotstring at the start. Over the
--- real files and the real loader, every readable line now works and one notice
--- names the file and the line left out.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local RELOADED = { "hotstrings.engine.loader", "hotstrings.engine.catalogue.config",
	"hotstrings.engine.catalogue.readable_source", "hotstrings.engine.catalogue.damaged_files" }
local NOTIFIER = "platform.focus.application_notifier"
local I18N = "core.i18n.engine.i18n"
local LINES, WHOLE = "dialog.hotstrings.lines_left_out", "dialog.hotstrings.file_left_out"
local DAMAGED = '"secretword" = { output = "\\uD800" }'
local UNREADABLE = "[[near\n= = =\n"
local CHOICES = '[hotstrings.groups]\nmagickey = true\n"ext:alpha:words" = true\n'
	.. '[hotstrings.modules]\nmagickey = { text_expansion_git = true, text_expansion_symbols = true }\n'
	.. '"ext:alpha:words" = { near = true }\n'
local BINDING = '[extension.hotstring_bindings.mine]\ncategory = "magickey"\n'
	.. 'feature_section = "hotstrings.magic_key"\nsource = "common"\nsections = ["text_expansion_git"]\n'

local function row(trigger) return '"' .. trigger .. '" = { output = "b" }' end

--- A section whose damaged line, the third, stands between two hotstrings.
local function damaged(section)
	return table.concat({ "[[" .. section .. "]]", row("zzfirst"), DAMAGED, row("zzlast"), "" }, "\n")
end

--- Runs body(w, sent) over the given files, every notice kept in `sent`.
local function with_files(files, body)
	World.run(function(w)
		local previous, sent = {}, {}
		for _, name in ipairs({ NOTIFIER, I18N }) do previous[name] = package.loaded[name] end
		for _, name in ipairs(RELOADED) do previous[name], package.loaded[name] = package.loaded[name], nil end
		package.loaded[NOTIFIER] = { send = function(text) sent[#sent + 1] = text; return true end }
		local i18n = previous[I18N] or require(I18N)
		package.loaded[I18N] = setmetatable({ get = function(key) return key .. "|{1}" .. (key == LINES and "|{2}" or "") end }, { __index = i18n })
		local ok, problem = pcall(function()
			w.config = require("hotstrings.engine.catalogue.config")
			World.put(w, "config.toml", CHOICES)
			for path, text in pairs(files) do World.put(w, path, text) end
			w.roots = { w.dir .. "/ext" }
			helpers.assert_true(w.config.init(w.engine, w.hot, w.on_change))
			body(w, sent)
		end)
		for name in pairs({ [NOTIFIER] = true, [I18N] = true }) do package.loaded[name] = previous[name] end
		for _, name in ipairs(RELOADED) do package.loaded[name] = previous[name] end
		if not ok then error(problem, 0) end
	end)
end

--- The start of the driver, then the category a trigger fires from.
local function start(w) helpers.assert_eq(select(2, w.config.load_all(nil, true)), true, "the start keeps the hotstrings") end

local function group_of(w, trigger)
	for _, mapping in ipairs(w.engine.live or {}) do
		if mapping.trigger == trigger then return mapping.group end
	end
	return nil
end

local function assert_readable_lines(w, sent, file)
	helpers.assert_true(group_of(w, "zzfirst") ~= nil, "the line before works")
	helpers.assert_true(group_of(w, "zzlast") ~= nil, "the line after works")
	helpers.assert_nil(group_of(w, "secretword"))
	helpers.assert_eq(sent, { LINES .. "|" .. file .. "|3" })
	helpers.assert_eq(World.logged(w, "error", "secretword"), 0, "the text of the line stays out of the log")
end

helpers.describe("a damaged line of a file of the user's own (damaged-user-files)", function()
	helpers.it("costs only itself in an additional personal file", function()
		local files = { ["hotstrings/work.toml"] = damaged("near"), ["hotstrings/personal_hotstrings.toml"] = "[[a]]\n" }
		with_files(files, function(w, sent)
			start(w)
			assert_readable_lines(w, sent, "work.toml")
			helpers.assert_eq(World.read(w.hot .. "/work.toml"), files["hotstrings/work.toml"], "the file is left as it is")
		end)
	end)

	helpers.it("costs only itself in the user's copy of a shipped category", function()
		with_files({ ["hotstrings/magickey.toml"] = damaged("text_expansion_symbols") }, function(w, sent)
			start(w)
			assert_readable_lines(w, sent, "magickey.toml")
			helpers.assert_eq(group_of(w, "zzfirst"), "magickey")
		end)
	end)

	helpers.it("costs only itself in an extension", function()
		with_files({ ["ext/alpha/hotstrings/words.toml"] = damaged("near") }, function(w, sent)
			start(w)
			assert_readable_lines(w, sent, "words.toml")
			helpers.assert_eq(group_of(w, "zzfirst"), "ext:alpha:words")
		end)
	end)

	helpers.it("costs only itself in the file an extension gives a shipped category", function()
		with_files({ ["ext/alpha/manifest.toml"] = BINDING, ["ext/alpha/hotstrings/mine.toml"] = damaged("text_expansion_git"),
			["ext/alpha/hotstrings/words.toml"] = "[[near]]\n" .. row("zzwords") .. "\n" }, function(w, sent)
			start(w)
			assert_readable_lines(w, sent, "mine.toml")
			helpers.assert_eq(group_of(w, "zzwords"), "ext:alpha:words", "the extension's other file still loads")
			helpers.assert_eq(w.config.get_category("magickey").sections.text_expansion_git.count, 2)
		end)
	end)

	helpers.it("leaves the section to the user's copy that declares it, damaged or not", function()
		with_files({ ["ext/alpha/manifest.toml"] = BINDING,
			["ext/alpha/hotstrings/mine.toml"] = "[[text_expansion_git]]\n" .. row("zzbound") .. "\n",
			["hotstrings/magickey.toml"] = damaged("text_expansion_git") }, function(w, sent)
			start(w)
			assert_readable_lines(w, sent, "magickey.toml")
			helpers.assert_nil(group_of(w, "zzbound"), "the extension does not add its own section to the user's")
		end)
	end)

	helpers.it("gives the shipped category back when nothing of the user's copy can be read", function()
		with_files({ ["hotstrings/magickey.toml"] = UNREADABLE }, function(w, sent)
			start(w)
			helpers.assert_true(w.config.get_category("magickey").sections.text_expansion_git.count > 1)
			helpers.assert_eq(sent, { WHOLE .. "|magickey.toml" })
		end)
	end)

	helpers.it("takes the readable lines of a file cut short after a healthy load, and tells it", function()
		with_files({ ["hotstrings/work.toml"] = "[[near]]\n" .. row("zzfirst") .. "\n" .. row("zzgone") .. "\n" }, function(w, sent)
			start(w)
			World.put(w, "hotstrings/work.toml", "[[near]]\n" .. row("zzfirst") .. '\n"zzgone" = { outp')
			helpers.assert_eq(select(2, w.config.reload()), true)
			helpers.assert_true(group_of(w, "zzfirst") ~= nil)
			helpers.assert_nil(group_of(w, "zzgone"), "the line cut short no longer fires")
			helpers.assert_eq(sent, { LINES .. "|work.toml|3" })
		end)
	end)

	helpers.it("keeps the last healthy version of a file of which nothing can be read any more", function()
		with_files({ ["hotstrings/work.toml"] = "[[near]]\n" .. row("zzfirst") .. "\n" }, function(w, sent)
			start(w)
			World.put(w, "hotstrings/work.toml", UNREADABLE)
			helpers.assert_eq(select(2, w.config.reload()), true)
			helpers.assert_true(group_of(w, "zzfirst") ~= nil)
			helpers.assert_eq(sent, { LINES .. "|work.toml|1, 2" })
		end)
	end)
end)

helpers.describe("a bound file that is missing (damaged-user-files)", function()
	local MODULE = "hotstrings.engine.catalogue.damaged_files"
	local LOGGER, SHIM = "core.logger.engine.logger", "core.logger.engine.shim"

	--- The errors each logger received while a missing bound file was read.
	--- @param usable boolean Whether the driver's own logger loads as a logger.
	local function errors_of(usable)
		local previous, seen = { [LOGGER] = package.loaded[LOGGER], [SHIM] = package.loaded[SHIM] }, {}
		local function recording(name)
			return { error = function(tag, format, ...) seen[#seen + 1] = { name, tag, format:format(...) } end }
		end
		package.loaded[LOGGER] = usable and recording("driver") or "not a logger"
		package.loaded[SHIM] = recording("shared")
		local missing = os.tmpname()
		os.remove(missing)
		local ok, problem = pcall(function()
			local committed = select(3, helpers.fresh_module(MODULE).source({ path = missing, only_sections = { "near" } },
				function() return nil, false end, false))
			helpers.assert_eq(committed, false, "the category keeps its own sections")
		end)
		for _, name in ipairs({ LOGGER, SHIM }) do package.loaded[name] = previous[name] end
		if not ok then error(problem, 0) end
		return seen, "cannot parse the bound file '" .. missing .. "': the file is missing."
	end

	helpers.it("is told once, under this module's name, in the driver's log or the shared one without it", function()
		for name, usable in pairs({ driver = true, shared = false }) do
			local seen, message = errors_of(usable)
			helpers.assert_eq(seen, { { name, MODULE, message } }, name)
		end
	end)
end)

helpers.describe("a section name of the user's own (damaged-user-files)", function()
	helpers.it("leaves a section name TOML refuses bare as it is written", function()
		for _, name in ipairs({ "Équipe d'été", "with spaces", ".probe", "a..b" }) do
			with_files({ ["hotstrings/work.toml"] = "[_meta]\ndelay = 1\n[[" .. name .. "]] # mine\n" .. row("zzfirst")
				.. "\nbroken\n" .. row("zzlast") .. "\n" }, function(w, sent)
				start(w)
				helpers.assert_true(group_of(w, "zzfirst") ~= nil and group_of(w, "zzlast") ~= nil, name)
				helpers.assert_eq(sent, { LINES .. "|work.toml|5" }, name)
			end)
		end
	end)
end)
