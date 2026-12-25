--- tests/unit/hotstrings/engine/dynamic/personal_info/test_personal_expansion.lua

--- ==============================================================================
--- MODULE: Personal Info Tag Expansion
--- DESCRIPTION:
--- What an @-tag types: which keystrokes collect or drop a tag, what is
--- injected, recorded and previewed, and how typing falls back without the
--- replacement primitive.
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

helpers.describe("personal tags: typing (personal-tags-typing)", function()
	helpers.it("types the fields of the letters, tab separated, privately (personal-tags-typing)", function()
		local w = started()
		helpers.assert_eq(w.combo("pn"), "consume")
		local injected = w.injected[1]
		helpers.assert_eq(injected.n_back, 3)
		helpers.assert_eq(injected.echoed, "AdaByron")
		helpers.assert_eq(injected.source, "personal")
		helpers.assert_eq(injected.private, true)
		helpers.assert_eq(injected.emitted[1], 9, "eight characters and one tab")
		helpers.assert_eq(injected.emitted[2], "Ada\tByron")
		helpers.assert_eq(injected.emitted[3], "AdaByron")
		helpers.assert_eq(w.trace(), "type:Ada,tab,type:Byron")
		helpers.assert_eq(w.metrics[1], "@pn" .. STAR .. "=AdaByron")
		helpers.assert_eq(w.classified, "@pn" .. STAR)
		helpers.assert_eq(w.delay[1], require("hotstrings.engine.personal_info.tags").SECTION)
		helpers.assert_eq(w.key(STAR, "@pn"), nil, "the tag is spent")
		helpers.assert_eq(w.combo("p", { elapsed = 3 }), "consume")
		helpers.assert_eq(w.delay[2], 3)
	end)

	helpers.it("upper-cases a field whose letter is upper case and types a named tag (personal-tags-typing)", function()
		local w = started()
		helpers.assert_eq(w.combo("Np"), "consume")
		helpers.assert_eq(w.injected[1].echoed, "BYRONAda")
		helpers.assert_eq(w.combo("tel"), "consume")
		helpers.assert_eq(w.injected[2].echoed, "0612")
		helpers.assert_eq(w.injected[2].n_back, 4)
	end)

	helpers.it("types nothing when any letter has no value (personal-tags-typing)", function()
		local w = started()
		for _, combo in ipairs({ "px", "pz", "xp" }) do
			helpers.assert_eq(w.combo(combo), nil, combo)
		end
		helpers.assert_eq(#w.injected, 0)
		local resolve = w.info._resolve_combo_for_test
		local info, letters = { first_name = "A", city = "C" }, { p = "first_name", P = "city" }
		helpers.assert_eq(#resolve(info, letters, "p"), 0, "two case twins naming different fields")
		helpers.assert_eq(resolve(info, { p = "first_name", P = "first_name" }, "p")[1], "A")
		helpers.assert_eq(resolve(info, { P = "city" }, "p")[1], "C", "an alias matches the other case")
		helpers.assert_eq(resolve(info, { p = "city" }, "P")[1], "C")
		helpers.assert_eq(#resolve(info, letters, "1"), 0)
		helpers.assert_eq(#resolve(info, letters, nil), 0)
		helpers.assert_eq(#resolve(info, letters, "\255"), 0)
		helpers.assert_eq(#resolve({ phone_number = "" }, {}, "tel"), 0)
		helpers.assert_eq(#resolve(info, letters, ""), 0)
		local values, fields = resolve(info, { c = "city" }, "cc")
		helpers.assert_eq(#values, 0, "the credit card tag is a name, not two letters")
		values, fields = resolve(info, { q = "city" }, "qq")
		helpers.assert_eq(table.concat(values, ","), "C,C")
		helpers.assert_eq(table.concat(fields, ","), "city,city")
		helpers.assert_eq(w.info.get_info().first_name, "Ada", "the live tables are put back")
	end)

	helpers.it("accepts letters of any script and drops the tag on anything else (personal-tags-typing)", function()
		local w = started(nil, '[info]\nfirst_name = "Ada"\n[letters]\n"é" = "first_name"\n')
		helpers.assert_eq(w.combo("é"), "consume")
		helpers.assert_eq(w.injected[1].n_back, 2)
		for _, other in ipairs({ "1", " ", "ab", "@" }) do
			w.key("@", "")
			w.key("p", "@")
			w.key(other, "@p")
			helpers.assert_eq(w.key(STAR, "@p"), nil, other)
		end
		helpers.assert_eq(#w.injected, 1)
	end)

	helpers.it("needs the @ and ignores an empty keystroke (personal-tags-typing)", function()
		local w = started()
		w.key("p", "")
		helpers.assert_eq(w.key(STAR, "p"), nil)
		w.key("@", "")
		helpers.assert_eq(w.key(STAR, "@"), nil, "an empty tag")
		w.key("@", "")
		w.key("", "@")
		w.key("p", "@")
		helpers.assert_eq(w.key(STAR, "@p"), "consume", "an empty keystroke changes nothing")
	end)

	helpers.it("discards a tag the screen no longer shows (personal-tags-typing)", function()
		for _, buffer in ipairs({ "", "p", "x@q", "@px" }) do
			local w = started()
			w.key("@", "")
			w.key("p", "@")
			helpers.assert_eq(w.key(STAR, buffer), nil, buffer)
			helpers.assert_eq(w.key(STAR, "@p"), nil, "it stays discarded")
		end
		local w = started()
		w.key("@", "")
		w.key("p", "@")
		helpers.assert_eq(w.key(STAR, nil), nil)
		w.key("@", nil)
		w.key("p", "@")
		helpers.assert_eq(w.key(STAR, "text @p"), "consume")
	end)

	helpers.it("is dropped by shortcuts, navigation, escape and return (personal-tags-typing)", function()
		local drops = { { flags = { cmd = true } }, { flags = { ctrl = true } }, { code = 53 }, { code = 36 },
			{ code = 76 }, { code = 123 }, { code = 124 }, { code = 125 }, { code = 126 } }
		for index, extra in ipairs(drops) do
			local w = started()
			w.key("@", "")
			w.key("p", "@")
			helpers.assert_eq(w.key("x", "@p", extra), nil)
			helpers.assert_eq(w.key(STAR, "@p"), nil, "case " .. index)
		end
		for _, code in ipairs({ 52, 54, 35, 37, 75, 77, 122, 127 }) do
			local w = started()
			w.key("@", "")
			w.key("p", "@", { code = code })
			helpers.assert_eq(w.key(STAR, "@p"), "consume", "code " .. code .. " is an ordinary key")
		end
	end)

	helpers.it("follows Backspace inside the tag (personal-tags-typing)", function()
		local function back(w, buffer, flags) return w.key("", buffer, { code = 51, flags = flags }) end
		local w = started()
		w.key("@", "")
		w.key("p", "@")
		w.key("é", "@p")
		helpers.assert_eq(back(w, "@pé"), nil)
		helpers.assert_eq(w.key(STAR, "@p"), "consume", "one whole character removed")
		w.key("@", "")
		w.key("p", "@")
		back(w, "@p")
		w.key("n", "@")
		helpers.assert_eq(w.key(STAR, "@n"), "consume")
		w.key("@", "")
		back(w, "@")
		w.key("p", "")
		helpers.assert_eq(w.key(STAR, "@p"), nil, "deleting the @ ends the tag")
		w.key("@", "")
		w.key("p", "@")
		back(w, "@p", { alt = true })
		w.key("p", "@")
		helpers.assert_eq(w.key(STAR, "@p"), nil, "a word deletion ends the tag")
		back(w, "")
		w.key("@", "")
		w.key("p", "@")
		helpers.assert_eq(w.key(STAR, "@p"), "consume")
	end)

	helpers.it("reads the event itself without a context (personal-tags-typing)", function()
		local w = started()
		w.key("@", "", { no_ctx = true })
		w.key("p", "@", { no_ctx = true })
		helpers.assert_eq(w.raw, false)
		helpers.assert_eq(w.key(STAR, "@p", { no_ctx = true }), "consume")
		helpers.assert_eq(w.delay[2], nil)
		w.key("@", "", { no_ctx = true })
		helpers.assert_eq(w.key(nil, "@", { no_ctx = true }), nil)
	end)

	helpers.it("leaves a tag claimed by a static hotstring to it (personal-tags-typing)", function()
		for _, claim in ipairs({ { true, false, false }, { false, true, false }, { false, false, true } }) do
			local w = started()
			local asked
			w.keymap.classify_trigger = function(trigger) asked = trigger return table.unpack(claim) end
			w.key("@", "my")
			helpers.assert_eq(asked, "my@")
			w.keymap.classify_trigger = function() return false, false, false end
			w.key("p", "@")
			helpers.assert_eq(w.key(STAR, "@p"), nil, "collection never began")
		end
		local w = started()
		w.keymap.classify_trigger = function(trigger) return trigger == "@p" .. STAR, false, false end
		helpers.assert_eq(w.combo("p"), nil, "the whole trigger is a static hotstring")
		w.keymap.classify_trigger = function() return false, false, false end
		helpers.assert_eq(w.key(STAR, "@p"), nil, "and the tag is dropped")
		local partial = started()
		partial.keymap.classify_trigger = function(trigger) return false, trigger == "@p" .. STAR, true and trigger ~= "@" end
		helpers.assert_eq(partial.combo("p"), "consume", "only an exact claim counts at the magic key")
		local blind = started({ without = { "classify_trigger" } })
		helpers.assert_eq(blind.combo("p"), "consume")
		helpers.assert_true(blind.errors[1]:find("classify_trigger is missing", 1, true) ~= nil)
	end)

	helpers.it("types nothing when the tracker changes while it asks the keymap (personal-tags-typing)", function()
		local changes = {
			function(w) w.info.disable() end,
			function(w) w.info.enable() end,
			function(w) w.info.set_trigger_char(STAR) end,
			function(w) w.info.stop() end,
		}
		for index, change in ipairs(changes) do
			-- A disabled or stopped tracker is re-armed only through a reset, so only the
			-- changes that leave it listening can show that no tag began at the "@".
			if index == 2 or index == 3 then
				local at_sign = started()
				at_sign.keymap.classify_trigger = function() change(at_sign) return false, false, false end
				at_sign.key("@", "")
				at_sign.keymap.classify_trigger = function() return false, false, false end
				at_sign.key("p", "@")
				helpers.assert_eq(at_sign.key(STAR, "@p"), nil, "no tag after change " .. index)
			end
			local magic = started()
			magic.key("@", "")
			magic.key("p", "@")
			magic.keymap.classify_trigger = function() change(magic) return false end
			helpers.assert_eq(magic.key(STAR, "@p"), nil, "change " .. index)
			helpers.assert_eq(#magic.injected, 0, "change " .. index)
		end
	end)

	helpers.it("lets the key through without a delay answer or past the delay (personal-tags-typing)", function()
		local w = started()
		w.keymap.dynamic_rule_within_delay = function() return false end
		helpers.assert_eq(w.combo("p"), nil)
		helpers.assert_eq(#w.injected, 0)
		w.keymap.dynamic_rule_within_delay = nil
		helpers.assert_eq(w.combo("p"), nil)
		helpers.assert_eq(#w.injected, 0)
		helpers.assert_true(w.errors[1]:find("dynamic_rule_within_delay is missing", 1, true) ~= nil)
	end)

	helpers.it("does nothing while disabled or in an application without hotstrings (personal-tags-typing)", function()
		local w = started()
		w.info.disable()
		helpers.assert_eq(w.combo("p"), nil)
		w.info.enable()
		w.key("@", "")
		w.key("p", "@")
		w.lang = false
		helpers.assert_eq(w.key(STAR, "@p"), nil)
		helpers.assert_eq(w.asked_personal, true)
		w.lang = true
		helpers.assert_eq(w.key(STAR, "@p"), nil, "the tag did not survive the application")
		helpers.assert_eq(#w.injected, 0)
	end)

	helpers.it("ignores keys it receives while its own replacement runs (personal-tags-typing)", function()
		local w = started()
		local nested
		w.keymap.inject_dynamic = function()
			nested = { w.key("@", ""), w.key("p", "@"), w.key(STAR, "@p") }
			return true
		end
		helpers.assert_eq(w.combo("p"), "consume")
		helpers.assert_eq(nested[3], nil)
		helpers.assert_eq(w.key(STAR, "@p"), nil, "nothing collected from the nested keys")
	end)

	helpers.it("keeps the key when the replacement is refused (personal-tags-typing)", function()
		local w = started({ reject = true })
		helpers.assert_eq(w.combo("p"), nil)
		helpers.assert_eq(#w.metrics, 0)
		helpers.assert_true(w.errors[1]:find("rejected the personal-info replacement", 1, true) ~= nil, w.errors[1])
		local failed = started({ strokes = false })
		helpers.assert_eq(failed.combo("p"), nil)
		helpers.assert_true(failed.errors[1]:find("field could not be dispatched", 1, true) ~= nil)
		local tabless = started({ stroke = "tab" })
		helpers.assert_eq(tabless.combo("pn"), nil)
		helpers.assert_true(tabless.errors[1]:find("Tab could not be dispatched", 1, true) ~= nil)
	end)
end)

helpers.describe("personal tags: without the replacement primitive (personal-tags-fallback)", function()
	local function fallback(options)
		options = options or {}
		options.without = options.without or {}
		options.without[#options.without + 1] = "inject_dynamic"
		return started(options)
	end

	helpers.it("erases the tag and types the fields in one owned transaction (personal-tags-fallback)", function()
		local w = fallback()
		helpers.assert_eq(w.combo("pn"), "consume")
		helpers.assert_eq(w.trace(), "arm:3:,suppress,with:tx,delete,delete,delete,type:Ada,tab,type:Byron,finish:tx")
		helpers.assert_eq(w.notified[1], "Ada\tByron")
		helpers.assert_eq(w.notified[2], "hotstring")
		helpers.assert_eq(w.notified[3], 3)
		helpers.assert_eq(w.notified[4], "personal")
		helpers.assert_eq(w.notified[6], true)
		helpers.assert_eq(w.metrics[1], "@pn" .. STAR .. "=AdaByron")
		local bare = fallback({ no_metrics = true, without = { "suppress_rescan" } })
		helpers.assert_eq(bare.combo("p"), "consume")
		helpers.assert_eq(bare.trace(), "arm:2:,with:tx,delete,delete,type:Ada,finish:tx")
		helpers.assert_eq(#bare.errors, 0)
	end)

	helpers.it("cancels the whole transaction when any key fails (personal-tags-fallback)", function()
		for _, case in ipairs({ { { stroke = "delete" }, "Backspace" }, { { strokes = false }, "field" },
			{ { stroke = "tab" }, "Tab" } }) do
			local w = fallback(case[1])
			helpers.assert_eq(w.combo("pn"), nil, case[2])
			helpers.assert_eq(w.events[#w.events], "cancel:tx")
			helpers.assert_true(w.errors[1]:find("fallback " .. case[2] .. " could not be dispatched", 1, true) ~= nil,
				w.errors[1])
		end
	end)

	helpers.it("reports a transaction that cannot be closed or a keymap without one (personal-tags-fallback)", function()
		local w = fallback({ close = "throw" })
		helpers.assert_eq(w.combo("p"), nil)
		helpers.assert_true(w.errors[1]:find("close failed: shut (emission: ok)", 1, true) ~= nil, w.errors[1])
		for _, name in ipairs({ "arm_synthetic", "with_synthetic_transaction", "finish_synthetic", "cancel_synthetic" }) do
			local missing = fallback({ without = { name } })
			helpers.assert_eq(missing.combo("p"), nil, name)
			helpers.assert_eq(missing.trace(), "", name)
			helpers.assert_true(missing.errors[1]:find("synthetic-transaction API", 1, true) ~= nil)
		end
	end)
end)

helpers.describe("personal tags: the preview (personal-tags-preview)", function()
	local function collecting(w, combo)
		w.key("@", "")
		for letter in combo:gmatch(".") do w.key(letter, "@") end
		return w
	end

	helpers.it("shows each value masked by its field (personal-tags-preview)", function()
		local w = collecting(started(), "pn")
		helpers.assert_eq(w.preview("hello @pn"), "first_name:Ada ⇥ last_name:Byron")
		helpers.assert_eq(#w.injected, 0)
	end)

	helpers.it("shows nothing unless the tag being collected is on screen (personal-tags-preview)", function()
		local w = started()
		helpers.assert_eq(w.preview("@p"), nil, "never collected")
		collecting(w, "p")
		helpers.assert_eq(w.preview("@n"), nil)
		helpers.assert_eq(w.preview("@p@"), nil)
		helpers.assert_eq(w.preview("p"), nil)
		helpers.assert_eq(w.preview(nil), nil)
		helpers.assert_eq(w.preview("@p"), "first_name:Ada")
		w.keymap.classify_trigger = function(trigger) return trigger == "@p" .. STAR end
		helpers.assert_eq(w.preview("@p"), nil, "a static hotstring claims it")
		w.keymap.classify_trigger = function() return false end
		w.info.disable()
		helpers.assert_eq(w.preview("@p"), nil)
		local unknown = collecting(started(), "x")
		helpers.assert_eq(unknown.preview("@x"), nil)
	end)

	helpers.it("withholds every value when the classification is unreachable (personal-tags-preview)", function()
		for _, fields in ipairs({ false, {} }) do
			local w = collecting(started({ fields = fields }), "p")
			helpers.assert_eq(w.preview("@p"), ("•"):rep(8))
			helpers.assert_true(w.errors[1]:find("classification unavailable", 1, true) ~= nil)
		end
	end)
end)
