--- tests/support/diagnostics/tooltip_canvas_world.lua

--- ==============================================================================
--- MODULE: Tooltip Paint Probe World
--- DESCRIPTION:
--- Controlled ports for the native tooltip paint diagnostic: a virtual clock, a
--- recording canvas, styled text, the product formatter and renderer, and the
--- catalogue reader. A test runs the whole probe and breaks one answer at a
--- time. No pixel is painted and nothing here is native evidence.
--- ==============================================================================

local helpers = require("tests.helpers")
local driver = helpers.driver_root():gsub("[/\\]$", "")
local ids = require("core.text.engine.repo_paths").ids
local repo = driver:sub(1, #driver - #ids["ergoptia.macos"] - 1)
local SCRIPT = repo .. "/" .. ids.tools .. "/diagnostics/macos_tooltip_canvas.lua"

local M = {}

M.DIRECTORY = SCRIPT:match("^(.+)/[^/]+$")
M.SOURCE_ROOT = "/frozen"
M.ROOT = M.SOURCE_ROOT .. "/" .. ids["ergoptia.macos"]:match("^(.*)/[^/]+$")

--- Makes one closed-file userdata with the given fields and methods.
local function userdata_over(fields)
	local value = assert(io.tmpfile()); assert(value:close())
	debug.setmetatable(value, { __index = fields })
	return value
end

local function drain(world)
	for _ = 1, 2000 do
		local best
		for index, entry in ipairs(world.queue) do
			if not best or entry.at < world.queue[best].at then best = index end
		end
		if not best then return end
		local entry = table.remove(world.queue, best)
		world.clock = entry.at
		if not entry.stopped then entry.callback() end
	end
end
M.drain = drain

--- Builds the styled text a painted canvas reports back.
local function native_text(world)
	local font = { name = ".AppleSystemUIFont", size = 14, __luaSkinType = "NSFont" }
	local color = { white = 1, red = 0.25, green = 0.5, blue = 0.75, alpha = 0.9, __luaSkinType = "NSColor" }
	local run = { starts = 1, ends = 4, attributes = { color = color, font = font, extra = "not measured" } }
	local second = { starts = 5, ends = 9, attributes = { color = color, font = font } }
	return userdata_over({ asTable = function() return { "✨ MMMM", run, second, __luaSkinType = "NSAttributedString" } end })
end

--- Builds one recording canvas.
local function canvas(world, kind)
	local value = { showing = false, deleted = false, kind = kind }
	value[3] = kind == "stacked"
		and { action = "fill", frame = { x = 3, y = 4, w = 5, h = 6, extra = 1 } }
		or { frame = { x = 1, y = 2, w = 300, h = 90 }, text = native_text(world) }
	value[4] = kind == "stacked" and { action = "fill" } or nil
	function value.isShowing(self)
		local answer = world.fault("showing", self)
		if answer ~= nil then return answer end
		return self.showing
	end
	function value.delete(self) self.deleted = true end
	function value.frame() return { x = 10, y = 20, w = 320, h = 100, __luaSkinType = "NSRect" } end
	function value.minimumTextSize(_, index, styled)
		assert(index == 3, "measured on a foreign element")
		world.measured[#world.measured + 1] = styled
		return { w = #world.measured, h = 17 }
	end
	function value.imageFromCanvas(self)
		if world.fault("capture", self.kind) then return nil end
		return { size = function() return { w = 640, h = 200 } end,
			saveToFile = function(_, path, scale, format)
				assert(scale == false and format == "PNG", "a capture must be an untouched PNG")
				local answer = world.fault("export", path)
				if answer ~= nil then return answer end
				world.images[#world.images + 1] = path
				return true
			end }
	end
	return value
end

--- Builds the product renderer the probe drives.
local function renderer(world)
	local module = { canvas = userdata_over({}) }
	-- The painted canvas is a userdata natively; its methods live in this double.
	local panel, stacked = canvas(world, "panel"), canvas(world, "stacked")
	debug.setmetatable(module.canvas, { __index = panel, __newindex = panel })
	world.panel, world.stacked = panel, stacked
	function module.render(blocks, state, shown)
		world.renders[#world.renders + 1] = { blocks = blocks, state = state }
		local answer = world.fault("render", #world.renders)
		if answer ~= nil then return answer end
		panel.showing = true
		shown()
		world.fault("shown", shown)
		return true
	end
	function module.render_stacked(rows, options, shown)
		world.rows[#world.rows + 1] = { row = rows[1], count = #rows, options = options }
		local answer = world.fault("render_stacked", #world.rows)
		if answer ~= nil then return answer end
		module.stacked_canvas = stacked
		stacked.showing = true
		shown()
		world.fault("shown_stacked", shown)
		return true
	end
	local function hide(target, name)
		return function()
			local answer = world.fault(name, target)
			if answer ~= nil then return answer end
			target.showing = false
			return true
		end
	end
	module.hide, module.hide_stacked = hide(panel, "hide"), hide(stacked, "hide_stacked")
	return module
end

--- Loads a function whose source is a chosen production file.
local function formatter(world)
	local source = world.fault("formatter_source") or "@" .. M.ROOT .. "/macos/core/ui/ui/tooltip/llm.lua"
	local assemble = assert(load("local made = ... return function(state, count) return made(state, count) end",
		source))(function(state, count) return { state = state, count = count } end)
	local wanted = world.fault("formatter_name") or "assemble_blocks"
	local code = "local other, " .. wanted .. " = ... return function() return " .. wanted .. ", other end"
	return assert(load(code))(1, world.fault("formatter") or assemble)
end

local CATALOGUE = {
	["autocorrection.toml"] = { meta = { glyph = "✓" } },
	["magickey.toml"] = { meta = { glyph = "✦" } },
	["defaults.toml"] = { sections = { glyphs = { personal = "✎", global_default = "•" } } },
}

--- Builds the module loader of the frozen product.
local function loader(world, env)
	local loaded = {
		["core.ui.ui.tooltip.config"] = { fonts = { main = ".AppleSystemUIFont", bold = ".AppleSystemUIFontBold" },
			sizes = { main = 14 }, colors = { glyph_badge = { white = 0.1 } } },
		["core.text.engine.toml_codec.reader"] = { parse = function(path)
			local folder, file = path:match("^(.*)/([^/]+)$")
			assert(folder == M.ROOT .. "/_shared/hotstrings/data/catalogue", "foreign catalogue: " .. path)
			local answer = world.fault("catalogue", file)
			if answer ~= nil then return answer or nil end
			return CATALOGUE[file]
		end },
	}
	world.modules = loaded
	return function(name)
		if name == "hs.json" then return env.hs.json end
		if name == "core.ui.ui.tooltip.renderer" then
			world.renderer = renderer(world)
			world.fault("renderer", world.renderer)
			return world.renderer
		end
		if name == "core.ui.ui.tooltip.llm" then
			local storage = env.package.loaded["core.fs.adapters.storage"]
			local key = "synthetic_input.next_tag_sequence_v2"
			world.fault("before_reservation", storage)
			if not world.fault("skip_read") then world.read = storage.get(key) end
			if not world.fault("skip_write") then world.stored = storage.set(world.fault("key") or key, world.fault("value") or 7) end
			world.fault("after_reservation", storage)
			world.logger = env.package.loaded["core.logger.engine.logger"]
			return { show_predictions = formatter(world) }
		end
		return assert(loaded[name], "unexpected module " .. name)
	end
end

--- Starts the actual probe against a controlled world.
--- @param faults table|nil Named hooks changing one answer.
--- @return table world Ports and published files; `drain` runs its clock.
function M.start(faults)
	local world = { faults = faults or {}, queue = {}, clock = 0, renders = {}, rows = {}, images = {},
		measured = {}, written = {} }
	world.fault = function(name, ...)
		local hook = world.faults[name]
		if hook then return hook(world, ...) end
	end
	world.config = { source_root = M.SOURCE_ROOT, output_dir = "/out", expected_version = "1.2.3" }
	local env = setmetatable({}, { __index = _G })
	world.env, env._G = env, env
	local hs = { processInfo = { version = "1.2.3", processID = 12 },
		screen = { mainScreen = function() return not world.fault("screen") and {} or nil end },
		fs = { attributes = function(path) return world.fault("existing", path) end },
		styledtext = {
			fontInfo = function(font)
				assert(font.size == 14, "foreign font size")
				return { fontName = world.fault("font", font.name) or "native " .. font.name }
			end,
			new = function(text, style) return { text = text, font = style.font } end,
		} }
	hs.json = {
		read = function(path)
			assert(path == M.DIRECTORY .. "/probe-config.json", "foreign configuration: " .. path)
			return world.config
		end,
		write = function(value, path, pretty, replace)
			assert(pretty == true and replace == true)
			if world.fault("write", path) then return false end
			world.written[path] = value
			return true
		end,
	}
	hs.timer = { doAfter = function(delay, callback)
		if world.fault("timer", delay) then return nil end
		assert(delay == 0.1, "unexpected delay")
		local entry = { at = world.clock + delay, callback = callback }
		world.queue[#world.queue + 1] = entry
		return { stop = function() entry.stopped = true end }
	end }
	env.hs = hs
	env.package = { path = "kept", loaded = {} }
	env.os = { rename = function(from, to)
		if world.fault("rename", from) then return nil end
		world.written[to], world.written[from] = world.written[from], nil
		return true
	end }
	env.require = loader(world, env)
	world.fault("prepare", env)
	assert(loadfile(SCRIPT, "t", env))()
	return world
end

--- Runs a probe to the end and returns its receipt.
function M.outcome(faults)
	local world = M.start(faults)
	drain(world)
	return world.written["/out/result.json"], world
end

return M
