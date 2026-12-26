--- tests/unit/shortcuts/text_actions/test_wrap_on_type_gates.lua

--- ==============================================================================
--- MODULE: Wrap-On-Type Gates (Linux)
--- DESCRIPTION:
--- Which keys open or end the selection window, and every reason
--- shortcuts/engine/wrap_on_type gives the typed symbol back instead of
--- replacing a selection.
--- ==============================================================================

local helpers = require("tests.helpers")
local Wrap = require("shortcuts.engine.wrap_on_type")
local EvdevCodes = require("platform.input.evdev_codes")

local capture = require("tests.support.logger_capture")

local TAG = " shortcuts.engine.wrap_on_type "

local CODE = {}
for code, name in pairs(EvdevCodes.CONTROL_NAME_OF) do CODE[name] = code end

local function world(context)
	local w = { active = true, primary = "old", reads = 0, typed = {}, epoch = 1, delivered = true }
	local opts = {
		is_active = function() if w.on_active then w.on_active() end; return w.active end,
		get_pair = function(char)
			w.asked = char
			if w.on_pair then w.on_pair() end
			if char == "(" then return { left = "(", right = ")" } end
		end,
		read_primary = function()
			w.reads = w.reads + 1
			if w.on_read then w.on_read() end
			if w.read_raises then error("no selection") end
			return w.read_ok ~= false, w.primary
		end,
		type_text = function(text, owner, on_attempt)
			w.typed[#w.typed + 1] = text
			w.owner = owner
			if w.type_script then return w.type_script(owner, on_attempt) end
			return w.delivered
		end,
	}
	if context then opts.context_epoch = function() if w.on_epoch then w.on_epoch() end; return w.epoch end end
	w.wrap = Wrap.new(opts)
	function w.key(fields) return w.wrap.on_key(fields) end
	function w.select()
		w.wrap.on_pointer_down()
		w.primary = "chosen"
	end
	function w.symbol(mods) return w.key({ char = "(", mods = mods }) end
	return w, opts
end

local function register_window()
	helpers.it("opens on a pointer press, Shift+navigation or Ctrl+A, and on nothing else", function()
		for _, name in ipairs({ "up", "down", "left", "right", "home", "end", "pageup", "pagedown" }) do
			local w = world()
			helpers.assert_eq(w.key({ code = CODE[name], mods = { shift = true } }), false, name)
			helpers.assert_eq(w.wrap.selection_window_open(), true, name)
		end
		for label, detail in pairs({
			plain = { code = CODE.left, mods = {} },
			alt = { code = CODE.left, mods = { shift = true, alt = true } },
			meta = { code = CODE.left, mods = { shift = true, meta = true } },
			["no mods"] = { code = CODE.left },
			other = { code = CODE.escape, mods = { shift = true } },
			["ctrl b"] = { char = "b", mods = { ctrl = true } },
			["ctrl alt a"] = { char = "a", mods = { ctrl = true, alt = true } },
			["ctrl meta a"] = { char = "a", mods = { ctrl = true, meta = true } },
			["plain a"] = { char = "a", mods = {} },
		}) do
			local w = world()
			helpers.assert_eq(w.key(detail), false, label)
			helpers.assert_eq(w.wrap.selection_window_open(), false, label)
		end
		local w = world()
		w.key({ char = "A", mods = { ctrl = true } })
		helpers.assert_eq(w.wrap.selection_window_open(), true, "Ctrl+Shift+A too")
		w.key({ code = CODE.left, mods = { shift = true } })
		helpers.assert_eq(w.reads, 1, "an open window keeps its baseline")
		w.wrap.end_selection_window()
		helpers.assert_eq(w.wrap.selection_window_open(), false)
	end)

	helpers.it("opens nothing while off or unreadable", function()
		for label, set in pairs({
			off = function(w) w.active = false end,
			refused = function(w) w.read_ok = false end,
			raises = function(w) w.read_raises = true end,
			["no text"] = function(w) w.primary = false end,
		}) do
			for _, open in ipairs({
				function(w) w.wrap.on_pointer_down() end,
				function(w) w.key({ code = CODE.left, mods = { shift = true } }) end,
				function(w) w.key({ char = "a", mods = { ctrl = true } }) end,
			}) do
				local w = world()
				set(w)
				open(w)
				helpers.assert_eq(w.wrap.selection_window_open(), false, label)
			end
		end
		local w = world()
		w.active = false
		w.wrap.on_pointer_down()
		helpers.assert_eq(w.reads, 0, "off reads nothing")
	end)
end

local function register_refusals()
	helpers.it("wraps a changed selection with the pair typed", function()
		local w = world()
		w.select()
		helpers.assert_eq(w.symbol(), true)
		helpers.assert_eq(w.typed, { "(chosen)" })
		helpers.assert_eq(w.wrap.selection_window_open(), false)
		helpers.assert_eq(w.symbol(), false, "the window served once")
	end)

	helpers.it("types the symbol whenever anything is missing", function()
		for label, set in pairs({
			["no window"] = function(w) w.wrap.end_selection_window() end,
			ctrl = function() return { ctrl = true } end,
			alt = function() return { alt = true } end,
			meta = function() return { meta = true } end,
			off = function(w) w.active = false end,
			unreadable = function(w) w.read_ok = false end,
			["not text"] = function(w) w.primary = false end,
			empty = function(w) w.primary = "" end,
			unchanged = function(w) w.primary = "old" end,
			["off before typing"] = function(w) w.on_read = function() w.active = false end end,
		}) do
			local w = world()
			w.select()
			local mods = set(w)
			helpers.assert_eq(w.symbol(mods), false, label)
			helpers.assert_eq(#w.typed, 0, label)
		end
		local w = world()
		w.select()
		helpers.assert_eq(w.key({ char = "x" }), false, "no pair for this character")
		helpers.assert_eq(w.key(nil), false)
		helpers.assert_eq(w.key("("), false)
	end)

	helpers.it("gives up when another input arrives between two steps", function()
		for _, step in ipairs({ "on_pair", "on_active", "on_read" }) do
			local w = world()
			w.select()
			w[step] = function() w[step] = nil; w.wrap.end_selection_window() end
			helpers.assert_eq(w.symbol(), false, step)
			helpers.assert_eq(#w.typed, 0, step)
		end
	end)
end

local function register_reentry()
	helpers.it("asks and reads nothing while off", function()
		for _, open in ipairs({ { code = CODE.left, mods = { shift = true } }, { char = "a", mods = { ctrl = true } } }) do
			local w = world()
			w.active = false
			w.key(open)
			helpers.assert_eq(w.reads, 0)
		end
		local w = world()
		w.select()
		w.active = false
		w.symbol()
		helpers.assert_eq(w.reads, 1, "only the baseline read")
	end)

	helpers.it("forgets the old selection when a new one cannot be opened", function()
		for label, again in pairs({
			pointer = function(w) w.wrap.on_pointer_down() end,
			["ctrl a"] = function(w) w.key({ char = "a", mods = { ctrl = true } }) end,
		}) do
			local w = world()
			w.select()
			w.active = false
			again(w)
			helpers.assert_eq(w.wrap.selection_window_open(), false, label)
		end
	end)

	helpers.it("keeps the window a press opened while the key read the context", function()
		local w = world(true)
		w.select()
		w.on_epoch = function() w.on_epoch = nil; w.wrap.on_pointer_down() end
		helpers.assert_eq(w.symbol(), false)
		helpers.assert_eq(w.wrap.selection_window_open(), true)
		helpers.assert_eq(#w.typed, 0)
	end)

	helpers.it("asks for the pair of an empty character when the key types none", function()
		local w = world()
		w.select()
		w.key({ code = CODE.escape })
		helpers.assert_eq(w.asked, "")
	end)

	helpers.it("logs why a symbol was wrapped, typed or swallowed", function()
		local function after_selecting(set)
			local w = world()
			w.select()
			set(w)
			return capture(function() w.symbol() end)
		end
		helpers.assert_eq(after_selecting(function(w) w.primary = "old" end),
			{ "debug" .. TAG .. "PRIMARY unchanged since the selection window opened — typing the key (withheld)." })
		helpers.assert_eq(after_selecting(function(w) w.read_raises = true end),
			{ "warn" .. TAG .. "PRIMARY selection read failed; passing the input through." })
		local wrapping = "debug" .. TAG .. "Wrapping a 6-byte selection."
		helpers.assert_eq(after_selecting(function() end), { wrapping })
		helpers.assert_eq(after_selecting(function(w) w.delivered = false end),
			{ wrapping, "warn" .. TAG .. "Selection wrap was refused — the symbol is typed instead." })
		helpers.assert_eq(after_selecting(function(w) w.type_script = function() return false, true end end),
			{ wrapping, "warn" .. TAG .. "Selection wrap stopped after attempting output; the original symbol is suppressed." })
		helpers.assert_eq(after_selecting(function(w) w.type_script = function() error("uinput", 0) end end),
			{ wrapping, "error" .. TAG .. "Selection wrap raised: uinput." })
	end)
end

local function register_context()
	helpers.it("needs a whole, unchanged context revision", function()
		for label, epoch in pairs({ negative = -1, fraction = 1.5, text = "1", missing = false }) do
			local w = world(true)
			w.epoch = epoch
			w.wrap.on_pointer_down()
			helpers.assert_eq(w.wrap.selection_window_open(), false, label)
			helpers.assert_eq(w.reads, 0, label)
			w.epoch = 1
			w.select()
			w.epoch = epoch
			helpers.assert_eq(w.symbol(), false, label)
			helpers.assert_eq(w.wrap.selection_window_open(), false, label)
		end
		local w = world(true)
		w.epoch = 0
		w.select()
		helpers.assert_eq(w.symbol(), true, "zero is a revision")
		w.select()
		w.epoch = 2
		helpers.assert_eq(w.symbol(), false, "another window")
		w.select()
		w.on_read = function() w.epoch = w.epoch + 1 end
		helpers.assert_eq(w.symbol(), false, "moved while reading")
		w.on_read = nil
		w.on_epoch = function() w.on_epoch = nil; w.wrap.end_selection_window() end
		w.wrap.on_pointer_down()
		helpers.assert_eq(w.wrap.selection_window_open(), false, "an input inside the revision read")
	end)
end

local function register_output()
	helpers.it("keeps the symbol back once output was attempted", function()
		for label, case in pairs({
			["refused untouched"] = { false, function() return false end },
			["refused after a key down"] = { true, function(_, attempt) attempt(); return false end },
			["reported attempt"] = { true, function() return false, true end },
			["raised untouched"] = { false, function() error("uinput") end },
			["raised after a key down"] = { true, function(_, attempt) attempt(); error("uinput") end },
		}) do
			local w = world()
			w.select()
			w.type_script = case[2]
			helpers.assert_eq(w.symbol(), case[1], label)
		end
	end)

	helpers.it("lets the writer check that the wrap is still wanted", function()
		local w = world(true)
		w.select()
		w.symbol()
		helpers.assert_eq({ w.owner.current(), w.owner.cached() }, { true, true })
		w.active = false
		helpers.assert_eq({ w.owner.current(), w.owner.cached() }, { false, true })
		w.active, w.epoch = true, 2
		helpers.assert_eq({ w.owner.current(), w.owner.cached() }, { false, false })
		w.epoch = 1
		w.wrap.end_selection_window()
		helpers.assert_eq({ w.owner.current(), w.owner.cached() }, { false, false })
	end)

	helpers.it("refuses to start without its dependencies", function()
		local _, opts = world()
		for _, name in ipairs({ "is_active", "get_pair", "read_primary", "type_text" }) do
			local partial = {}
			for key, value in pairs(opts) do if key ~= name then partial[key] = value end end
			local ok, err = pcall(Wrap.new, partial)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(err:find("wrap-on-type requires a " .. name .. " function", 1, true) ~= nil, err)
		end
		local ok, err = pcall(Wrap.new, nil)
		helpers.assert_true(not ok and err:find("wrap-on-type options must be a table", 1, true) ~= nil, tostring(err))
		opts.context_epoch = 3
		ok, err = pcall(Wrap.new, opts)
		helpers.assert_true(not ok and err:find("wrap-on-type context_epoch must be a function", 1, true) ~= nil, tostring(err))
	end)
end

helpers.describe("Linux wrap-on-type gates", function()
	register_window()
	register_refusals()
	register_context()
	register_output()
	register_reentry()
end)
