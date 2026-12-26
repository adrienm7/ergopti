--- tests/unit/shortcuts/text_actions/test_wrap_symbol_store.lua

--- ==============================================================================
--- MODULE: Wrap Symbol Store Refusals (Linux)
--- DESCRIPTION:
--- The wrap-symbol choices are never written over a configuration that cannot
--- be read, and a refused write says so instead of reporting success.
--- ==============================================================================

local helpers = require("tests.helpers")
local Settings = require("shortcuts.engine.wrap_symbol_settings")
local Writer = require("core.text.engine.toml_codec.writer")
local capture = require("tests.support.logger_capture")

local TAG = " shortcuts.engine.wrap_symbol_settings "

--- The lines this module logged while body ran; the writer's own are not its.
local function own_lines(body)
	local own = {}
	for _, line in ipairs(capture(body)) do
		if line:find(TAG, 1, true) then own[#own + 1] = line end
	end
	return own
end

local function content_of(path)
	local handle = io.open(path, "r")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

local function with_config(content, body)
	local path = os.tmpname()
	local handle = assert(io.open(path, "w"))
	handle:write(content)
	handle:close()
	local ok, err = pcall(body, path)
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

local function switch_off(candidate)
	candidate.wrap_symbol_states["("] = false
	return true
end

local function refusal(call, text)
	local ok, err = pcall(call)
	helpers.assert_eq(ok, false, text)
	helpers.assert_true(tostring(err):find(text, 1, true) ~= nil, "says " .. text .. ", not " .. tostring(err))
end

local function register_refusals()
	helpers.it("needs a path and a mutation", function()
		refusal(function() Settings.read("") end, "wrap symbol settings need the configuration path")
		refusal(function() Settings.read(nil) end, "wrap symbol settings need the configuration path")
		refusal(function() Settings.commit("x") end, "a wrap symbol mutation needs its function")
		helpers.assert_eq(Settings.CANCELLED, "wrap_mutation_cancelled")
	end)

	helpers.it("leaves a malformed file as it is and says why", function()
		with_config("[broken\nvalue =", function(path)
			local before = content_of(path)
			local committed, reason = Settings.commit(path, switch_off)
			helpers.assert_eq(committed, false)
			helpers.assert_true(reason:find("configuration is malformed", 1, true) ~= nil, reason)
			helpers.assert_eq(content_of(path), before)
		end)
	end)

	helpers.it("reports an unreadable file and a refused write", function()
		local directory = os.getenv("TMPDIR") or "/tmp"
		local committed, reason = Settings.commit(directory, switch_off)
		helpers.assert_eq(committed, false)
		helpers.assert_true(reason:find("configuration is unreadable: ", 1, true) ~= nil, reason)
		with_config("", function(path)
			local write = Writer.batch_write
			Writer.batch_write = function() return false, "disk_full" end
			local ok, written, why = pcall(Settings.commit, path, switch_off)
			Writer.batch_write = write
			helpers.assert_eq({ ok, written, why }, { true, false, "disk_full" })
		end)
	end)

	helpers.it("writes nothing when the mutation changes no choice", function()
		with_config('[other]\nvalue = 1\n', function(path)
			local write = Writer.batch_write
			local writes = 0
			Writer.batch_write = function() writes = writes + 1; return false, "unexpected" end
			local ok, committed = pcall(Settings.commit, path, function() return true end)
			Writer.batch_write = write
			helpers.assert_eq({ ok, committed, writes }, { true, true, 0 })
			helpers.assert_eq(select(2, Settings.commit(path, function() return "yes" end)), Settings.CANCELLED,
				"only true keeps a mutation")
		end)
	end)
end

local function register_choices()
	helpers.it("keeps the choices a mutation leaves alone", function()
		with_config('[shortcuts.wrap_symbols.states]\n"(" = false\n', function(path)
			helpers.assert_true(Settings.commit(path, function(candidate)
				candidate.wrap_symbol_states["["] = false
				return true
			end))
			helpers.assert_eq(Settings.read(path).states, { ["("] = false, ["["] = false })
		end)
	end)

	helpers.it("says in the log what was saved, refused or outdated", function()
		with_config('[shortcuts.wrap_symbols.states]\n"(" = "no"\n', function(path)
			local lines = capture(function() Settings.read(path) end)
			helpers.assert_eq(#lines, 1)
			helpers.assert_true(lines[1]:find("wrap_symbols", 1, true) ~= nil, lines[1])
		end)
		with_config("", function(path)
			helpers.assert_eq(own_lines(function() Settings.commit(path, switch_off) end),
				{ "info" .. TAG .. "Wrap symbol choices saved." })
			helpers.assert_eq(own_lines(function() Settings.commit(path, function() return false end) end), {},
				"a canceled mutation is no failure")
			local write = Writer.batch_write
			Writer.batch_write = function() return false, "disk_full" end
			local ok, lines = pcall(own_lines, function()
				Settings.commit(path, function(candidate) candidate.wrap_symbol_states["["] = false; return true end)
			end)
			Writer.batch_write = write
			helpers.assert_eq({ ok, lines }, { true, { "error" .. TAG .. "Wrap symbol choices were not saved: disk_full." } })
			lines = own_lines(function() Settings.commit(path, function() error("broken mutation", 0) end) end)
			helpers.assert_eq(lines, { "error" .. TAG .. "Wrap symbol choices were not saved: broken mutation." })
		end)
	end)

	helpers.it("leaves the view it read untouched and keeps both custom ends active", function()
		with_config('[shortcuts.wrap_symbols]\ncustom = [{ left = "«", right = "»" }]\n', function(path)
			local view = Settings.read(path)
			local active = Settings.active_pairs({}, view)
			helpers.assert_eq(active["«"], { left = "«", right = "»" })
			helpers.assert_eq(active["»"], { left = "«", right = "»" })
			helpers.assert_true(Settings.commit(path, function(candidate)
				candidate.custom_wrap_symbols[2] = { left = "|", right = "|" }
				return true
			end))
			helpers.assert_eq(#Settings.read(path).custom, 2)
			helpers.assert_eq(Settings.read(path).custom[1].left, "«")
		end)
	end)
end

helpers.describe("Linux wrap symbol store", function()
	register_refusals()
	register_choices()
end)
