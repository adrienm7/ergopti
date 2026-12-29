--- tests/unit/keyboard/tap_hold/loader/test_loader_sources.lua

--- ==============================================================================
--- MODULE: The Files The Tap-Hold Loader Reads (Linux)
--- DESCRIPTION:
--- What it takes from each file, and when: nothing of a read that failed, the
--- shared lists once, and of the shipped defaults only the keys that are keys.
--- ==============================================================================

local helpers = require("tests.helpers")

local TomlWriter = require("core.text.engine.toml_codec.writer")
local Fixture = require("tests.lua.keyboard.tap_hold_engine_fixture")

local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")

--- Runs `body` with every read of `path` answering `answer`'s values.
local function reading(path, answer, body)
	local kept = TomlWriter.read_classified
	TomlWriter.read_classified = function(asked, ...)
		if asked == path then return answer[1], answer[2], answer[3] end
		return kept(asked, ...)
	end
	local ok, err = pcall(body)
	TomlWriter.read_classified = kept
	if not ok then error(err, 0) end
end

--- Runs `body` on a defaults file: the shipped one with `extra` before its keys.
local function with_defaults(extra, body)
	local text, count = Fixture.read(DEFAULTS):gsub("\n%[tap_hold%.keys%.", function(header) return extra .. header end, 1)
	helpers.assert_eq(count, 1)
	local path = os.tmpname()
	Fixture.write(path, text)
	local ok, err = pcall(body, path)
	os.remove(path)
	if not ok then error(err, 0) end
end

helpers.describe("tap-hold loader: the files it reads (loader-sources)", function()
	helpers.it("takes nothing of a read that failed, even with bytes in hand", function()
		local Loader = helpers.load_module("tap_hold.engine.loader")
		reading("half.toml", { '[tap_hold.keys.tab]\ntap_action = "copy"\n', "error", "torn" }, function()
			local loaded = Loader.load(DEFAULTS, "half.toml")
			helpers.assert_eq({ loaded.user_error, loaded.keys }, { "unreadable", {} })
			helpers.assert_eq({ Loader.read_config("half.toml") }, { nil, "unreadable" })
		end)
		reading("odd.toml", { nil, "ok" }, function()
			helpers.assert_eq(Loader.load(DEFAULTS, "odd.toml").user_error, "unreadable")
		end)
	end)

	helpers.it("derives the tap-dance fields once", function()
		local Loader = helpers.load_module("tap_hold.engine.loader")
		local fields = Loader.tap_dance_fields()
		local all = fields.all
		helpers.assert_true(#all > 0, "the shared file lists the fields")
		fields.all = nil -- A second derivation would have nothing to walk.
		local ok, again = pcall(Loader.tap_dance_fields)
		fields.all = all
		helpers.assert_true(ok and again == fields, tostring(again))
	end)

	helpers.it("tells an unknown hold through the notice every system shares", function()
		local Loader, Notice = helpers.load_module("tap_hold.engine.loader"), require("tap_hold.engine.unknown_hold_notice")
		local kept, told = Notice.notify, nil
		Notice.notify = function(key_id, value, system, options) told = { key_id, value, system, options } end
		local ok, err = pcall(Loader.notify_unknown_hold, "alt_gr", "Maj")
		Notice.notify = kept
		helpers.assert_eq({ ok, err }, { true })
		helpers.assert_eq(told, { "alt_gr", "Maj", "linux", { level = "warning" } })
	end)

	helpers.it("calls a key the recommendation, though the shipped file says it is on", function()
		local Loader = helpers.load_module("tap_hold.engine.loader")
		with_defaults('\n[tap_hold.keys.escape]\nenabled = true\ntap_action = "copy"\n', function(path)
			local user = path .. ".user"
			Fixture.write(user, '[tap_hold.keys.escape]\ntap_action = "copy"\n')
			local report = Loader.key_report(path, user)
			os.remove(user)
			helpers.assert_eq(report.keys, { escape = "recommended" })
		end)
	end)

	helpers.it("leaves out a shipped key that is no table, and keeps the others", function()
		local Loader = helpers.load_module("tap_hold.engine.loader")
		with_defaults("\n[tap_hold.keys]\nspace = 3\n", function(path)
			local loaded = Loader.load_document(path, { tap_hold = { inherit_defaults = true } })
			helpers.assert_nil(loaded.keys.space)
			helpers.assert_eq(loaded.keys.left_alt.hold_layer, "nav")
			helpers.assert_nil(Loader.preset_keys(path).space)
		end)
	end)
end)
