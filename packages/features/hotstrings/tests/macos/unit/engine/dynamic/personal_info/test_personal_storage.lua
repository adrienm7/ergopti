--- tests/unit/hotstrings/engine/dynamic/personal_info/test_personal_storage.lua

--- ==============================================================================
--- MODULE: Personal Info Storage And Lifecycle
--- DESCRIPTION:
--- What the personal-information file is read as, written as and replaced by,
--- what a save commits or refuses, and what starting and stopping own.
--- ==============================================================================

local helpers = require("tests.helpers")

local Personal = require("tests.support.hotstrings.personal_info_world")

local STAR = Personal.STAR
local world = Personal.world
local started = Personal.started
local FILE = Personal.FILE

local Defaults = require("hotstrings.engine.personal_info.defaults")

local function decode(text) return require("core.text.engine.toml_codec.codec").decode(text) end

helpers.describe("personal info: the file (personal-info-file)", function()
	helpers.it("writes the defaults when there is no file (personal-info-file)", function()
		local w = world()
		helpers.assert_eq(w.start(), true)
		local written = decode(w.files["/p.toml"])
		for key, value in pairs(Defaults.info) do helpers.assert_eq(written.info[key], value, key) end
		for key, value in pairs(Defaults.letters) do helpers.assert_eq(written.letters[key], value, key) end
		helpers.assert_true(w.files["/p.toml"]:find("^# personal_info.toml") ~= nil)
		helpers.assert_true(w.files["/p.toml"]:find('\np = "first_name"\n', 1, true) ~= nil, "plain letters are bare keys")
		helpers.assert_true(w.files["/p.toml"]:sub(-1) == "\n")
		helpers.assert_eq(w.info.get_info().first_name, Defaults.info.first_name)
		helpers.assert_eq(w.info.get_letters().p, "first_name")
		w.info.get_info().first_name = "changed"
		helpers.assert_eq(Defaults.info.first_name, "Prénom", "the defaults are copied")
		w.info.get_letters().p = nil
		helpers.assert_eq(Defaults.letters.p, "first_name")
		helpers.assert_eq(w.info.save_info({}), false, "a default alias missing from the map cannot be written")
	end)

	helpers.it("places the file beside the configuration folder by default (personal-info-file)", function()
		for _, path in ipairs({ "", 5 }) do
			local w = world()
			w.info.start("/base/hs/", w.keymap, path, w.refresh)
			helpers.assert_eq(w.read_path, "/base/hs/../hotstrings/personal_info.toml")
		end
		local w = world()
		w.info.start(nil, w.keymap, nil, w.refresh)
		helpers.assert_eq(w.read_path, "../hotstrings/personal_info.toml")
		w.start("/x.toml")
	end)

	helpers.it("fills the fields the file omits and keeps added aliases (personal-info-file)", function()
		local w = started()
		local info = w.info.get_info()
		helpers.assert_eq(info.first_name, "Ada")
		helpers.assert_eq(info.city, "", "an empty value is the user's")
		helpers.assert_eq(info.country, Defaults.info.country)
		helpers.assert_eq(w.info.get_letters().z, "city")
		helpers.assert_eq(w.info.get_letters().p, "first_name")
		local empty = started(nil, "")
		helpers.assert_eq(empty.info.get_info().first_name, Defaults.info.first_name)
	end)

	helpers.it("refuses an unreadable or invalid file (personal-info-file)", function()
		local bad = { "= nonsense", "info = 3", "letters = 3", '[info]\nfirst_name = 3', '[letters]\np = 3',
			'[letters]\nzz = "city"', '[letters]\n"1" = "city"', '[letters]\n"é" = 4' }
		for _, content in ipairs(bad) do
			local w = world()
			w.files["/p.toml"] = content
			helpers.assert_eq(w.start(), false, content)
			helpers.assert_eq(w.intercept, nil, content)
			helpers.assert_true(#w.errors >= 1, content)
			helpers.assert_eq(w.files["/p.toml"], content, "never rewritten")
		end
		local w = world()
		w.read_error = true
		helpers.assert_eq(w.start(), false)
		helpers.assert_eq(w.files["/p.toml"], nil)
		helpers.assert_true(w.errors[1]:find("could not be read", 1, true) ~= nil)
		w.read_error = false
		helpers.assert_eq(w.start(), true, "a later start is admitted")
	end)

	helpers.it("takes the file another writer created first (personal-info-file)", function()
		local w = world()
		w.create = function(path) w.files[path] = FILE return false, "exists" end
		helpers.assert_eq(w.start(), true)
		helpers.assert_eq(w.info.get_info().first_name, "Ada")
		helpers.assert_eq(w.info.get_letters().z, "city")
		helpers.assert_eq(w.info.save_info({ city = "Lyon" }), true)
		helpers.assert_eq(w.expected.content, FILE)
		local broken = world()
		broken.create = function(path) broken.files[path] = "= x" return false, "exists" end
		helpers.assert_eq(broken.start(), false)
		local failed = world()
		failed.create = function() return false, "error" end
		helpers.assert_eq(failed.start(), false)
		helpers.assert_eq(failed.intercept, nil)
	end)
end)

helpers.describe("personal info: saving (personal-info-save)", function()
	helpers.it("revokes the preview, writes the whole table and publishes it (personal-info-save)", function()
		local w = started()
		local info = w.info.get_info()
		helpers.assert_eq(w.info.save_info({ city = 'Ly"on\\' }), true)
		helpers.assert_eq(w.trace(), "fence")
		helpers.assert_eq(w.candidate.city, 'Ly"on\\')
		helpers.assert_eq(w.candidate.first_name, "Ada")
		helpers.assert_eq(w.expected.content, FILE)
		helpers.assert_eq(w.expected.status, "ok")
		helpers.assert_eq(info.city, 'Ly"on\\', "consumers keep the same table")
		local written = decode(w.files["/p.toml"])
		helpers.assert_eq(written.info.city, 'Ly"on\\')
		helpers.assert_eq(written.info.last_name, "Byron")
		helpers.assert_eq(written.letters.z, "city")
		local first = w.files["/p.toml"]
		w.info.save_info({ city = "Nice" })
		helpers.assert_eq(w.expected.content, first, "the next save is fenced on the bytes just written")
	end)

	helpers.it("quotes an alias that is not a plain letter (personal-info-save)", function()
		local w = started(nil, '[letters]\n"é" = "city"\n')
		helpers.assert_eq(w.info.save_info({}), true)
		helpers.assert_true(w.files["/p.toml"]:find('\n"é" = "city"\n', 1, true) ~= nil)
		helpers.assert_eq(decode(w.files["/p.toml"]).letters["é"], "city")
	end)

	helpers.it("refuses an update it cannot write, before touching anything (personal-info-save)", function()
		local bad = { "text", { nope = "x" }, { city = 3 }, { [1] = "x" } }
		for index, update in ipairs(bad) do
			local w = started()
			helpers.assert_eq(w.info.save_info(update), false, "case " .. index)
			helpers.assert_eq(w.trace(), "")
			helpers.assert_eq(w.files["/p.toml"], FILE)
		end
		local nil_update = started()
		helpers.assert_eq(nil_update.info.save_info(nil), false)
		for _, broken in ipairs({ { "info", "city", false }, { "letters", "p", 4 }, { "letters", "zz", "city" } }) do
			local w = started()
			local target = broken[1] == "info" and w.info.get_info() or w.info.get_letters()
			target[broken[2]] = broken[3]
			helpers.assert_eq(w.info.save_info({}), false, broken[2])
			helpers.assert_eq(w.trace(), "")
		end
	end)

	helpers.it("refuses before the tracker started or after it stopped (personal-info-save)", function()
		local w = world()
		helpers.assert_eq(w.info.save_info({}), false)
		helpers.assert_true(w.errors[1]:find("before the personal%-info path") ~= nil)
		local stopped = started()
		stopped.info.stop()
		helpers.assert_eq(stopped.info.save_info({}), false)
		helpers.assert_true(stopped.errors[1]:find("registry refresher", 1, true) ~= nil)
	end)

	helpers.it("refuses while the visible preview cannot be revoked (personal-info-save)", function()
		local fences = { function() return false end, function() error("x") end, false }
		for _, fence in ipairs(fences) do
			local w = started()
			w.keymap.invalidate_hotstring_preview = fence or nil
			helpers.assert_eq(w.info.save_info({ city = "Lyon" }), false)
			helpers.assert_eq(w.candidate, nil)
			helpers.assert_eq(w.files["/p.toml"], FILE)
		end
		local detached = world()
		helpers.assert_eq(detached.info.start("/b/", nil, "/p.toml", detached.refresh), true)
		helpers.assert_eq(detached.info.save_info({ city = "Lyon" }), true, "no keymap, nothing to revoke")
	end)
end)

helpers.describe("personal info: saving, part 2 (personal-info-save)", function()
	helpers.it("keeps the live values when nothing changed on disk (personal-info-save)", function()
		local causes = {
			function(w) w.write = function() return false end end,
			function(w) w.write = function() return "yes" end end,
			function(w) w.refuse_refresh = true end,
			function(w) w.write = function() return false end; w.files["/p.toml"] = nil end,
			function(w) w.write = function() return false end; w.files["/p.toml"] = "= broken" end,
		}
		for index, cause in ipairs(causes) do
			local w = started()
			cause(w)
			helpers.assert_eq(w.info.save_info({ city = "Lyon" }), false, "case " .. index)
			helpers.assert_eq(w.info.get_info().city, "", "case " .. index)
			helpers.assert_eq(#w.warns, 0, "case " .. index)
		end
	end)

	helpers.it("adopts the file another writer saved meanwhile (personal-info-save)", function()
		local other = '[info]\nfirst_name = "Grace"\n[letters]\ny = "city"\n'
		local w = started()
		local info, letters = w.info.get_info(), w.info.get_letters()
		w.write = function() w.files["/p.toml"] = other return false end
		helpers.assert_eq(w.info.save_info({ city = "Lyon" }), false)
		helpers.assert_eq(info.first_name, "Grace")
		helpers.assert_eq(info.city, Defaults.info.city)
		helpers.assert_eq(letters.y, "city")
		helpers.assert_eq(letters.z, nil, "a removed alias is gone")
		helpers.assert_true(w.warns[1]:find("adopted the external winner", 1, true) ~= nil)
		w.write = nil
		helpers.assert_eq(w.info.save_info({}), true)
		helpers.assert_eq(w.expected.content, other)
		local refused = started()
		refused.write = function() refused.files["/p.toml"] = other refused.refuse_refresh = true return false end
		refused.info.save_info({})
		helpers.assert_eq(refused.info.get_info().first_name, "Ada")
		helpers.assert_eq(#refused.warns, 0)
		helpers.assert_true(refused.errors[#refused.errors]:find("external winner could not refresh", 1, true) ~= nil)
	end)
end)

helpers.describe("personal info: ownership (personal-info-lifecycle)", function()
	helpers.it("listens for the menu's magic key, else its own default (personal-info-lifecycle)", function()
		local cases = { { function() return "!" end, "!" }, { function() return nil end, STAR }, { false, STAR },
			{ function() return 7 end, "7" } }
		for _, case in ipairs(cases) do
			local w = world()
			w.keymap.get_trigger_char = case[1] or nil
			w.start()
			helpers.assert_eq(w.info.get_trigger_char(), case[2])
		end
		local w = world()
		w.info.start("/b/", "keymap", "/p.toml", w.refresh)
		helpers.assert_eq(w.info.get_trigger_char(), STAR)
		helpers.assert_eq(w.info.is_enabled(), true)
		helpers.assert_eq(w.intercept, nil, "nothing to register on")
	end)

	helpers.it("changes the magic key and drops the pending tag (personal-info-lifecycle)", function()
		local w = started()
		for _, bad in ipairs({ "", 3 }) do helpers.assert_eq(w.info.set_trigger_char(bad), false) end
		helpers.assert_eq(w.info.set_trigger_char(nil), false)
		helpers.assert_eq(w.info.get_trigger_char(), STAR)
		w.key("@", "")
		w.key("p", "@")
		helpers.assert_eq(w.info.set_trigger_char("!"), true)
		helpers.assert_eq(w.key("!", "@p"), nil, "the pending tag was dropped")
		helpers.assert_eq(w.key("@", ""), nil)
		w.key("p", "@")
		helpers.assert_eq(w.key("!", "@p"), "consume")
	end)

	helpers.it("enables and disables on an explicit boolean, dropping the tag (personal-info-lifecycle)", function()
		local w = started()
		helpers.assert_eq(w.info.set_enabled("yes"), false)
		helpers.assert_eq(w.info.is_enabled(), true)
		helpers.assert_eq(w.info.set_enabled(false), true)
		helpers.assert_eq(w.info.is_enabled(), false)
		helpers.assert_eq(w.info.set_enabled(true), true)
		helpers.assert_eq(w.info.is_enabled(), true)
		for _, toggle in ipairs({ w.info.enable, w.info.disable }) do
			w.info.enable()
			w.key("@", "")
			w.key("p", "@")
			helpers.assert_eq(toggle(), true)
			w.info.enable()
			helpers.assert_eq(w.key(STAR, "@p"), nil)
		end
	end)

	helpers.it("owns one keymap and refresher until stopped (personal-info-lifecycle)", function()
		local w = started()
		local intercept, preview = w.intercept, w.preview
		helpers.assert_eq(w.start(), true)
		helpers.assert_eq(w.intercept, intercept, "nothing registered twice")
		helpers.assert_eq(w.info.start("/b/", {}, "/p.toml", w.refresh), false)
		helpers.assert_eq(w.info.start("/b/", w.keymap, "/p.toml", function() end), false)
		w.info.stop()
		helpers.assert_eq(w.info.is_enabled(), false)
		w.info.enable()
		helpers.assert_eq(intercept({}, "", { chars = "@", flags = {} }), nil)
		helpers.assert_eq(preview("@p"), nil)
		helpers.assert_eq(w.start(), true)
		helpers.assert_true(w.intercept ~= intercept)
		helpers.assert_eq(intercept({}, "", { chars = "@", flags = {} }), nil, "the old callbacks stay dead")
	end)

	helpers.it("refuses a start from inside a start, or without a refresher (personal-info-lifecycle)", function()
		local w = world()
		helpers.assert_eq(w.info.start("/b/", w.keymap, "/p.toml"), false)
		helpers.assert_true(w.errors[1]:find("registry refresh transaction", 1, true) ~= nil)
		local nested
		w.keymap.register_interceptor = function() nested = w.start() end
		helpers.assert_eq(w.start(), true)
		helpers.assert_eq(nested, false)
	end)
end)

helpers.describe("personal info: ownership, part 2 (personal-info-lifecycle)", function()
	helpers.it("rolls back when a callback cannot be registered (personal-info-lifecycle)", function()
		for _, name in ipairs({ "register_interceptor", "register_preview_provider" }) do
			for _, failure in ipairs({ false, function() return false end, function() error("x") end }) do
				local w = world()
				w.files["/p.toml"] = FILE
				local kept = w.keymap[name]
				w.keymap[name] = failure or nil
				helpers.assert_eq(w.start(), false, name)
				helpers.assert_eq(w.info.is_enabled(), false, name)
				if w.intercept then helpers.assert_eq(w.key("@", ""), nil) end
				helpers.assert_eq(w.info.save_info({}), false, "no refresher kept")
				w.keymap[name] = kept
				helpers.assert_eq(w.start(), true, name)
			end
		end
	end)

	helpers.it("opens the editor on the live table (personal-info-lifecycle)", function()
		local w = started()
		w.info.open_editor()
		helpers.assert_eq(w.editor[1], w.info.get_info())
		helpers.assert_eq(w.editor[2], w.info.save_info)
		local none = started({ editor = false })
		none.info.open_editor()
		helpers.assert_true(none.errors[1]:find("editor UI module is not available", 1, true) ~= nil)
	end)
end)

--- Starts again, saving `update` while the start reads its file; returns the save's answer.
local function saved_while_reading(w, update)
	local fs = package.loaded["core.fs.adapters.file_system"]
	local read = fs.read_with_status
	local answer
	fs.read_with_status = function(path)
		fs.read_with_status = read
		w.trace()
		answer = w.info.save_info(update)
		return read(path)
	end
	helpers.assert_eq(w.start(), true)
	return answer
end

helpers.describe("personal info: saving while a start reads (personal-info-save)", function()
	helpers.it("refuses a save made before any file was read (personal-info-save)", function()
		local w = world()
		for key, value in pairs(Defaults.info) do w.info.get_info()[key] = value end
		for key, value in pairs(Defaults.letters) do w.info.get_letters()[key] = value end
		w.files["/p.toml"] = FILE
		helpers.assert_eq(saved_while_reading(w, { city = "Lyon" }), false)
		helpers.assert_eq(w.errors[1], "Personal-info save refused because its source snapshot is unavailable.")
		helpers.assert_eq(w.files["/p.toml"], FILE)
	end)

	helpers.it("revokes no preview of a keymap a stop or a rollback released (personal-info-save)", function()
		local stopped = started()
		stopped.info.stop()
		helpers.assert_eq(saved_while_reading(stopped, { city = "Lyon" }), true)
		helpers.assert_eq(stopped.trace(), "")
		helpers.assert_eq(decode(stopped.files["/p.toml"]).info.city, "Lyon")
		local rolled = started()
		rolled.info.stop()
		local register = rolled.keymap.register_preview_provider
		rolled.keymap.register_preview_provider = nil
		helpers.assert_eq(rolled.start(), false)
		rolled.keymap.register_preview_provider = register
		helpers.assert_eq(saved_while_reading(rolled, { city = "Nice" }), true)
		helpers.assert_eq(rolled.trace(), "")
		helpers.assert_eq(decode(rolled.files["/p.toml"]).info.city, "Nice")
	end)

	helpers.it("fences a save as a file still absent when the writer that won removed it (personal-info-save)", function()
		local w = world()
		w.create = function() return false, "exists" end
		helpers.assert_eq(w.start(), true)
		helpers.assert_eq(w.info.save_info({ city = "Lyon" }), true)
		helpers.assert_eq(w.expected.status, "absent")
	end)
end)

helpers.describe("personal info: defaults it cannot write (personal-info-file)", function()
	helpers.it("rolls back a first start whose defaults cannot be written (personal-info-file)", function()
		helpers.with_fresh_modules({ "hotstrings.engine.personal_info.defaults" }, function()
			package.loaded["hotstrings.engine.personal_info.defaults"] = {
				info = { first_name = 3 }, letters = { p = "first_name" } }
			local w = world()
			helpers.assert_eq(w.start(), false)
			helpers.assert_eq(w.errors[1], "Personal-info serializer rejected a non-string schema field.")
			helpers.assert_eq(w.errors[2],
				"Personal info tracker start rolled back after default configuration serialization.")
			helpers.assert_eq(w.files["/p.toml"], nil)
		end)
	end)

	helpers.it("resolves nothing for a combo that is not text, even one read as letters (personal-info-file)", function()
		local letters = { i = "city", n = "city", f = "city" }
		local info = world().info
		helpers.assert_eq(#info._resolve_combo_for_test({ city = "Lyon" }, letters, "inf"), 3)
		helpers.assert_eq(tostring(math.huge), "inf")
		local values, fields = info._resolve_combo_for_test({ city = "Lyon" }, letters, math.huge)
		helpers.assert_eq(#values + #fields, 0)
	end)
end)
