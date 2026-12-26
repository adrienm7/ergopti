--- tests/support/hotstrings/personal_info_world.lua

--- ==============================================================================
--- MODULE: Personal Info Tracker World
--- DESCRIPTION:
--- The @-tag tracker over an in-memory personal file, a recording keymap and a
--- recording desktop.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- The default magic key.
M.STAR = "\u{2605}"

local STAR = M.STAR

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
function M.world(options)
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

--- A small personal-information file.
M.FILE = '[info]\nfirst_name = "Ada"\nlast_name = "Byron"\nphone_number = "0612"\ncity = ""\n'
	.. '[letters]\nz = "city"\n'

--- A tracker started over the small file, or over `content`.
function M.started(options, content)
	local w = M.world(options)
	w.files["/p.toml"] = content or M.FILE
	assert(w.start() == true)
	return w
end

return M
