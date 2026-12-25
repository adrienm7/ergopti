--- tests/unit/hotstrings/engine/dynamic/personal_info/test_personal_storage.lua

--- ==============================================================================
--- MODULE: Personal Info Storage And Lifecycle
--- DESCRIPTION:
--- What the personal-information file is read as, written as and replaced by,
--- what a save commits or refuses, and what starting and stopping own.
--- ==============================================================================

local helpers = require("tests.helpers")

local STAR = "\u{2605}"

--- Installs a recording desktop: logger, file, synthetic input, editor and statistics.
local function install_desktop(w, options, note)
	local logger = helpers.make_logger_stub()
	logger.error = function(_, format, ...) w.errors[#w.errors + 1] = string.format(format, ...) end
	logger.warn = function(_, format, ...) w.warns[#w.warns + 1] = string.format(format, ...) end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.fs.adapters.file_system"] = {
		read_with_status = function(path)
			w.read_path = path
			if w.read_error then return nil, "error" end
			if w.files[path] == nil then return nil, "absent" end
			return w.files[path], "ok"
		end,
		create_if_absent = function(path, content)
			if w.create then return w.create(path, content) end
			w.files[path] = content
			return true, "created"
		end,
		write_if_unchanged = function(path, content, expected)
			w.expected = expected
			if w.write then return w.write(path, content) end
			w.files[path] = content
			return true
		end,
	}
	package.loaded["platform.input.synthetic_input"] = {
		emit_key_strokes = function(text) note("type:" .. text) return options.strokes ~= false end,
		emit_key_stroke = function(_, key) note(key) return options.stroke ~= key end,
	}
	package.loaded["layouts.engine.layers.terminators"] = {
		matches_magic_event = function(char, trigger) return char == trigger end }
	package.loaded["hotstrings.engine.expander.language_filter"] = {
		runs = function(personal) w.asked_personal = personal return w.lang end }
	package.loaded["hotstrings.ui.personal_info_editor"] = options.editor == false and {} or {
		open = function(info, save) w.editor = { info, save } end }
	package.loaded["metrics.engine"] = options.no_metrics and {} or {
		log_private_hotstring = function(trigger, text) w.metrics[#w.metrics + 1] = trigger .. "=" .. text end,
		notify_synthetic = function(...) w.notified = table.pack(...) end,
	}
	package.loaded["hotstrings.engine.catalogue.personal_info_fields"] = nil
	package.preload["hotstrings.engine.catalogue.personal_info_fields"] = nil
	if options.fields == false then
		package.preload["hotstrings.engine.catalogue.personal_info_fields"] = function() error("absent") end
	else
		package.loaded["hotstrings.engine.catalogue.personal_info_fields"] = options.fields or {
			for_preview = function(value, field) return field .. ":" .. value end }
	end
	package.loaded["hotstrings.engine.dynamic.personal_info"] = nil
	w.info = require("hotstrings.engine.dynamic.personal_info")
	package.preload["hotstrings.engine.catalogue.personal_info_fields"] = nil
end

--- A keymap that records what the tracker registers and asks of it.
local function recording_keymap(w, options, note)
	local keymap = {
		register_interceptor = function(fn) w.intercept = fn end,
		register_preview_provider = function(fn) w.preview = fn end,
		classify_trigger = function(trigger) w.classified = trigger return false, false, false end,
		invalidate_hotstring_preview = function() note("fence") return true end,
		dynamic_rule_within_delay = function(section, elapsed) w.delay = { section, elapsed } return true end,
		inject_dynamic = function(n_back, echoed, emit, source, private)
			w.injected[#w.injected + 1] = { n_back = n_back, echoed = echoed, source = source, private = private,
				emitted = table.pack(emit()) }
			return options.reject ~= true
		end,
		suppress_rescan = function() note("suppress") end,
		arm_synthetic = function(n_back, text) note("arm:" .. n_back .. ":" .. text) return "tx" end,
		with_synthetic_transaction = function(tx, fn) note("with:" .. tx) return fn() end,
		finish_synthetic = function(tx) note("finish:" .. tx) if options.close == "throw" then error("shut", 0) end end,
		cancel_synthetic = function(tx) note("cancel:" .. tx) end,
	}
	for _, name in ipairs(options.without or {}) do keymap[name] = nil end
	return keymap
end

--- Loads the tracker over an in-memory file, a recording keymap and a recording desktop.
local function world(options)
	options = options or {}
	local w = { errors = {}, warns = {}, events = {}, files = {}, metrics = {}, injected = {}, lang = true }
	local function note(text) w.events[#w.events + 1] = text end
	install_desktop(w, options, note)
	w.keymap = recording_keymap(w, options, note)
	function w.refresh(candidate, publisher)
		w.candidate = candidate
		if w.refuse_refresh then return false end
		return publisher()
	end
	function w.start(path)
		return w.info.start("/base/hs/", w.keymap, path or "/p.toml", w.refresh)
	end
	--- One keystroke; `buffer` is what was on screen before it.
	function w.key(char, buffer, extra)
		extra = extra or {}
		local event = { getFlags = function() return extra.flags or {} end, getKeyCode = function() return extra.code or 0 end,
			getCharacters = function(_, raw) w.raw = raw return char end }
		local ctx
		if not extra.no_ctx then ctx = { chars = char, flags = extra.flags or {}, elapsed = extra.elapsed } end
		return w.intercept(event, buffer, ctx)
	end
	--- Types "@<combo>" then the magic key, keeping the buffer as the screen would.
	function w.combo(combo, extra)
		local buffer = ""
		w.key("@", buffer)
		buffer = "@"
		for _, codepoint in utf8.codes(combo) do
			local letter = utf8.char(codepoint)
			w.key(letter, buffer)
			buffer = buffer .. letter
		end
		return w.key(STAR, buffer, extra)
	end
	function w.trace() local t = table.concat(w.events, ",") w.events = {} return t end
	return w
end

local FILE = '[info]\nfirst_name = "Ada"\nlast_name = "Byron"\nphone_number = "0612"\ncity = ""\n'
	.. '[letters]\nz = "city"\n'

local function started(options, content)
	local w = world(options)
	w.files["/p.toml"] = content or FILE
	assert(w.start() == true)
	return w
end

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
