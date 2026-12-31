--- tests/unit/keyboard/engine/config/test_tap_hold_file_outcomes.lua

--- ==============================================================================
--- MODULE: What A Save Of The Shared Tap-Hold File Publishes (macOS)
--- DESCRIPTION:
--- A save edits the bytes it read, line by line: every other line stays, and a
--- change that cannot be spelled so rewrites the file and says so. The old
--- Karabiner file is carried over once, and every refusal names its file.
--- ==============================================================================

local helpers = require("tests.helpers")

local TomlCodec = require("core.text.engine.toml.codec")

--- Runs `body` with the module fresh and everything it says kept.
local function session(body)
	local File = require("tap_hold.engine.file")
	local Logger = require("core.logger.engine.logger")
	local Outdated = require("settings.engine.migration.outdated")
	File._reset_for_test()
	local said = {}
	local kept = { Logger.warn, Logger.error, Logger.info, Outdated.report_in_file }
	for _, level in ipairs({ "warn", "error", "info" }) do
		Logger[level] = function(tag, fmt, ...) said[#said + 1] = level .. " " .. tag .. " " .. string.format(fmt, ...) end
	end
	Outdated.report_in_file = function(path, segments, detail)
		said[#said + 1] = "outdated " .. path .. " " .. table.concat(segments, ".") .. " " .. detail
	end
	local ok, err = pcall(body, File, said)
	Logger.warn, Logger.error, Logger.info, Outdated.report_in_file = kept[1], kept[2], kept[3], kept[4]
	File._reset_for_test()
	if not ok then error(err, 0) end
end

--- What was said since the last call.
local function drain(said)
	local seen = {}
	for index = 1, #said do seen[index], said[index] = said[index], nil end
	return seen
end

--- What a save publishes over `source` when `change` edits the decoded document.
local function saved(File, source, change)
	local document, shapes = TomlCodec.decode_with_shapes(source)
	change(document, shapes)
	local model = {}
	return File.encode({ writable = true, document = document, shapes = shapes, before = model, source_text = source }, model)
end

local REWRITTEN = "warn karabiner The tap-hold change cannot be written line by line; the file is rewritten whole "
	.. "and its comments are not kept."

local function source_of(File)
	return "# mine\n[_meta]\nschema_version = " .. File.registry().current
		.. "\n\n[box]\n# kept\none = 1\nlist = [1, 2]\n\n[box.inner]\nleaf = \"a\"\n"
end

--- A file written whole is read back, as one edited line by line is.
local function whole_cases()
	helpers.it("publishes no whole file that reads back as other settings", function()
		session(function(File)
			local decode = TomlCodec.decode
			local document, shapes = TomlCodec.decode_with_shapes("[box]\none = 1\n")
			local writes = {
				first = function() return File.encode(nil, {}) end,
				rewritten = function() return File.encode({ writable = true, document = document, before = {} }, {}) end,
				reset = function() return File.encode_reset(document, shapes, {}) end,
			}
			for name, write in pairs(writes) do
				helpers.assert_eq(type(write()), "string", name)
				for _, change in ipairs({
					function() return nil end,
					function() error("unreadable") end,
					function(text) local other = decode(text); other.lost = true; return other end,
				}) do
					TomlCodec.decode = change
					local written, detail = pcall(write)
					TomlCodec.decode = decode
					helpers.assert_eq({ written, detail }, { false, "the tap-hold file does not read back as the settings it holds" }, name)
				end
			end
		end)
	end)
end

local function line_cases()
	helpers.it("publishes the bytes it read when nothing changed", function()
		session(function(File, said)
			local source = source_of(File)
			helpers.assert_eq(saved(File, source, function() end), source)
			helpers.assert_eq(said, {})
		end)
	end)

	helpers.it("edits only the lines that changed and keeps the comments", function()
		session(function(File, said)
			local source = source_of(File)
			for name, case in pairs({
				changed = { function(d) d.box.one = 2 end, "one = 2" },
				["added"] = { function(d) d.box.two = true end, "two = true" },
				["longer list"] = { function(d, s) d.box.list[3] = 3 assert(s) end, "list = [1, 2, 3]" },
				["new table"] = { function(d) d.box.other = { x = 1 } end, "[box.other]" },
				["list turned scalar"] = { function(d) d.box.list = 4 end, "list = 4" },
			}) do
				local text = saved(File, source, case[1])
				helpers.assert_true(text:find(case[2], 1, true) ~= nil and text:find("# mine\n", 1, true) == 1
					and text:find("# kept\n", 1, true) ~= nil, name .. ": " .. text)
			end
			local without = saved(File, source, function(d) d.box.one = nil end)
			helpers.assert_true(without:find("one = 1", 1, true) == nil and without:find("# mine", 1, true) == 1, without)
			without = saved(File, source, function(d) d.box.inner = nil end)
			helpers.assert_true(without:find("inner", 1, true) == nil and without:find("# kept", 1, true) ~= nil, without)
			helpers.assert_eq(said, {})
		end)
	end)

	helpers.it("rewrites the file, and says so, when a change has no line of its own", function()
		session(function(File, said)
			local source = source_of(File)
			for name, change in pairs({
				["a new root leaf"] = function(d) d.loose = 1 end,
				["a list of tables"] = function(d) d.box.list = { { x = 1 } } end,
				["a float where an integer was"] = function(d) d.box.one = 1.0 end,
			}) do
				local text = saved(File, source, change)
				helpers.assert_nil(text:find("# mine", 1, true), name)
				helpers.assert_eq(drain(said), { REWRITTEN }, name)
				helpers.assert_eq(type(TomlCodec.decode(text)), "table", name)
			end
			local rooted = "loose = 1\n" .. source
			helpers.assert_nil(saved(File, rooted, function(d) d.loose = nil end):find("# mine", 1, true))
			helpers.assert_eq(drain(said), { REWRITTEN })
			local whole = File.encode({ writable = true, document = { box = { one = 1 } }, before = {},
				source_text = "= = =" }, {})
			helpers.assert_eq(TomlCodec.decode(whole).box.one, 1)
			helpers.assert_eq(drain(said), { REWRITTEN })
		end)
	end)

	helpers.it("never writes a file it cannot version, and says which version it met", function()
		session(function(File, said)
			local ok, err = pcall(File.encode, { writable = false, detail = "newer" }, {})
			helpers.assert_eq({ ok, err },
				{ false, "the tap-hold file was saved by a newer build or carries an unusable version (newer)" })
			local _, shapes = TomlCodec.decode_with_shapes("")
			ok, err = pcall(File.encode_reset, { _meta = { schema_version = 9999 } }, shapes, {})
			helpers.assert_eq({ ok, err },
				{ false, "the tap-hold file was saved by a newer build or carries an unusable version (9999)" })
			local file = File.read({ _meta = { schema_version = 9999 } }, nil, "u.toml")
			helpers.assert_eq({ file.writable, file.detail }, { false, "newer" })
			helpers.assert_eq(drain(said),
				{ "warn karabiner 'u.toml' was saved by a newer build (schema v9999); it is read as it is and never written." })
			file = File.read({ _meta = { schema_version = "x" } }, nil, "u.toml")
			helpers.assert_eq({ file.writable, file.detail }, { false, "invalid" })
			local told = drain(said)[1]
			helpers.assert_true(told:find("outdated u.toml _meta.schema_version ", 1, true) == 1
				and told:find("; the file is read as it is and never written", 1, true) ~= nil, told)
			helpers.assert_eq(File.read({}, nil, "u.toml").writable, true)
			helpers.assert_eq(drain(said), {})
		end)
	end)
end

local function data_cases()
	helpers.it("stops on shipped data it cannot read or parse, naming the file", function()
		session(function(File)
			local Paths = require("core.fs.engine.paths")
			local shared = Paths.shared
			local broken = os.tmpname()
			local handle = assert(io.open(broken, "w"))
			handle:write("= = =")
			handle:close()
			local function failing(target)
				Paths.shared = function() return target end
				local ok, err = pcall(File.context)
				Paths.shared = shared
				File._reset_for_test()
				helpers.assert_eq(ok, false)
				return err
			end
			local missing = failing("/nonexistent/x.toml")
			helpers.assert_true(missing:find("cannot read shipped tap-hold data '/nonexistent/x.toml': ", 1, true) == 1
				and #missing > #"cannot read shipped tap-hold data '/nonexistent/x.toml': ", missing)
			helpers.assert_eq(failing(broken), "shipped tap-hold data does not parse: " .. broken)
			os.remove(broken)
		end)
	end)

	helpers.it("reads its data once, until it is told to forget it", function()
		session(function(File)
			local first, registry = File.context(), File.registry()
			helpers.assert_true(File.context() == first and File.registry() == registry)
			File._reset_for_test()
			helpers.assert_true(File.context() ~= first and File.registry() ~= registry)
		end)
	end)

	helpers.it("pairs a key combination by its shared id and names one it does not know", function()
		session(function(File)
			local combo, pair = next(File.context().pair_of_combo)
			helpers.assert_eq({ File.pair_of_combo(combo), File.combo_of_pair(pair) }, { pair, combo })
			local ok, err = pcall(File.pair_of_combo, "nose")
			helpers.assert_eq({ ok, err }, { false, "macOS key combination 'nose' has no pair id" })
		end)
	end)

	helpers.it("places config.toml beside tap_hold.toml", function()
		session(function(File)
			helpers.assert_eq({ File.config_toml_path_for("/a/b/tap_hold.toml"), File.config_toml_path_for("tap_hold.toml") },
				{ "/a/b/config.toml", "config.toml" })
		end)
	end)

	helpers.it("accepts the hold names of the picker's aliases, both lists", function()
		session(function(File, said)
			local function hold(name)
				return File.key_binding({ tap_action = "copy", hold_modifier = name }, "where", "u.toml", "tab").hold
			end
			helpers.assert_eq({ hold("altgr"), hold("lctrl") }, { hold("alt_gr"), hold("ctrl") })
			helpers.assert_eq(drain(said), {})
		end)
	end)

	helpers.it("tells an unknown hold once, for the key that has it", function()
		session(function(File)
			local told = {}
			local notify = File.notify_unknown_hold
			File.notify_unknown_hold = function(key, value) told[#told + 1] = key .. " " .. value end
			for _ = 1, 2 do File.read({ tap_hold = { keys = { tab = { hold_modifier = "Nope" } } } }, nil, "u.toml") end
			File.notify_unknown_hold = notify
			helpers.assert_eq(told, { "tab Nope" })
		end)
	end)
end

--- A file system holding `files`, path to text; `refuses` names what it cannot do.
local function disk(files, refuses)
	return {
		read_with_status = function(path)
			if refuses == "read" then return nil, "error" end
			if files[path] then return files[path], "ok" end
			return nil, "absent"
		end,
		write_if_unchanged = function(path, text)
			if refuses == "write" then return false end
			files[path] = text
			return true
		end,
	}
end

local function legacy_cases()
	helpers.it("carries the old file over once, and says each thing it cannot do", function()
		session(function(File, said)
			local folder = os.tmpname()
			os.remove(folder)
			assert(os.execute('mkdir "' .. folder .. '"'))
			local target, old = folder .. "/tap_hold.toml", folder .. "/config_karabiner.toml"
			local function import(files, refuses)
				return { File.import_legacy(target, disk(files, refuses)) }
			end
			helpers.assert_eq(import({}), { true, "none" })
			helpers.assert_eq(import({}, "read"), { false, "unreadable" })
			helpers.assert_eq(drain(said), { "error karabiner Cannot read the old '" .. old .. "' — it is not carried over." })
			helpers.assert_eq(import({ [old] = "", [target] = "" }), { true, "kept" })
			helpers.assert_eq(drain(said), { "warn karabiner Both '" .. target .. "' and the old '" .. old
				.. "' exist: the old one is left as it is and not read." })
			helpers.assert_eq(import({ [old] = "= = =" }), { false, "unparseable" })
			helpers.assert_eq(drain(said), { "error karabiner Cannot parse the old '" .. old
				.. "' as TOML — it is not carried over; repair or remove it." })
			local SharedFile = require("tap_hold.engine.shared_file")
			local translate = SharedFile.from_karabiner
			SharedFile.from_karabiner = function() error("no such key", 0) end
			helpers.assert_eq(import({ [old] = "" }), { false, "untranslatable" })
			SharedFile.from_karabiner = translate
			helpers.assert_eq(drain(said), { "error karabiner The old '" .. old .. "' cannot be carried over: no such key." })
			local told
			helpers.assert_eq(import({ [old] = "" }, "write"), { false, "unpublished" })
			told = drain(said)
			helpers.assert_eq(told[#told], "error karabiner Cannot publish '" .. target .. "' from the old '" .. old
				.. "' — nothing was carried over.")
			helpers.assert_eq(import({ [old] = "" }), { true, "imported" })
			told = drain(said)
			helpers.assert_true(told[#told - 1]:find("error karabiner '" .. old .. "' was carried over into '" .. target
				.. "' but could not be renamed (", 1, true) == 1, told[#told - 1])
			helpers.assert_eq(told[#told], "info karabiner Carried the old '" .. old .. "' over into '" .. target .. "'.")
			assert(io.open(old, "w")):close()
			local files = { [old] = "" }
			helpers.assert_eq(import(files), { true, "imported" })
			helpers.assert_eq(drain(said), { "info karabiner Carried the old '" .. old .. "' over into '" .. target .. "'." })
			helpers.assert_eq(TomlCodec.decode(files[target])._meta.schema_version, File.registry().current)
			helpers.assert_true(io.open(old .. ".migrated") ~= nil)
			os.execute('rm -rf "' .. folder .. '"')
		end)
	end)
end

helpers.describe("Tap-hold file outcomes: whole files (tap-hold-file-outcomes)", whole_cases)
helpers.describe("Tap-hold file outcomes: lines (tap-hold-file-outcomes)", line_cases)
helpers.describe("Tap-hold file outcomes: shipped data (tap-hold-file-outcomes)", data_cases)
helpers.describe("Tap-hold file outcomes: old file (tap-hold-file-outcomes)", legacy_cases)
