--- tests/support/ai/engine/output/engine_core.lua

--- ==============================================================================
--- MODULE: Prediction Engine Over Scripted Neighbours, Common Part
--- DESCRIPTION:
--- Loads a fresh prediction engine whose log, preferences and clock are scripted
--- and leaves every other neighbour to a list of installers, so each world
--- (agent, offers, runtime) declares only the boundaries it scripts.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Fakes = require("tests.fakes")
local PreferencesFixture = require("tests.support.ai.preferences_fixture")

local ENGINE = "ai.engine.prediction.engine"
local RELOADED = {
	ENGINE, "ai.engine.settings.settings", "ai.engine.settings.trigger_settings", "ai.engine.settings.display_settings",
	"ai.engine.settings.profile_settings",
}
local FAKED = { "ai.engine.preferences", "core.logger.engine.shim", "core.i18n.engine.i18n",
	"platform.focus.secure_field_detector" }

--- Installs a logger that keeps every line as "level: text".
--- @param world table
local function install_logger(world)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(_, format, ...)
			local ok, text = pcall(string.format, format, ...)
			world.logs[#world.logs + 1] = level .. ": " .. (ok and text or "UNFORMATTABLE " .. format)
		end
	end
	world.logger = logger
	package.loaded["core.logger.engine.shim"] = logger
end

--- Installs the preferences and the secure field detector.
--- @param world table
--- @param defaults table Preferences every scenario starts from.
--- @param extra table|nil The scenario's own.
local function install_settings(world, defaults, extra)
	local stored = {}
	for key, value in pairs(defaults) do stored[key] = value end
	for key, value in pairs(extra or {}) do stored[key] = value end
	world.preferences = PreferencesFixture.new({ initial = stored })
	package.loaded["ai.engine.preferences"] = world.preferences
	package.loaded["platform.focus.secure_field_detector"] = {
		isSecureField = function() return world.secure == true end,
		isSecureApp = function() return false end, isUrlBar = function() return false end,
	}
end

--- Adds the questions a test asks about the log and the offer.
--- @param world table
local function add_observers(world)
	--- Whether one log line contains every given text.
	function world.logged(...)
		for _, line in ipairs(world.logs) do
			local found = true
			for _, text in ipairs({ ... }) do if not line:find(text, 1, true) then found = false end end
			if found then return true end
		end
		return false
	end

	--- The texts on offer.
	function world.offered()
		local texts = {}
		for index, candidate in ipairs(world.engine.get_suggestions()) do texts[index] = candidate.to_type end
		return table.concat(texts, "|")
	end
end

--- Runs body with a fresh engine over scripted neighbours.
--- @param spec table { state(opts) -> world, preferences(opts) -> table, faked, reloaded, installers,
---   options(world) -> init options, before_load(opts)?, finish(world)? }.
--- @param opts table|nil { prefs?, init? (extra or false init options), ... read by the spec }
--- @param body function Receives the world.
function M.run(spec, opts, body)
	opts = opts or {}
	local names, reloaded = {}, {}
	for _, list in ipairs({ RELOADED, spec.reloaded }) do for _, name in ipairs(list) do reloaded[#reloaded + 1] = name end end
	for _, list in ipairs({ reloaded, FAKED, spec.faked }) do for _, name in ipairs(list) do names[#names + 1] = name end end
	local restore = helpers.keep_loaded(names)
	local world = spec.state(opts)
	world.logs, world.notices = {}, {}
	install_logger(world)
	install_settings(world, spec.preferences(opts), opts.prefs)
	for _, install in ipairs(spec.installers) do install(world, opts) end
	for _, name in ipairs(reloaded) do package.loaded[name] = nil end
	local scheduler = Fakes.timer_scheduler()
	world.scheduler = scheduler
	local options = spec.options(world)
	options.scheduler = scheduler
	options.clock_ms = function() return world.clock or scheduler.now * 1000 end
	for key, value in pairs(opts.init or {}) do options[key] = value or nil end
	world.options = options
	if spec.before_load then spec.before_load(opts) end
	world.engine = require(ENGINE)
	world.engine.init(options)
	add_observers(world)
	if spec.finish then spec.finish(world) end
	local ok, err = pcall(body, world)
	restore()
	if not ok then error(err, 0) end
end

--- @return table owner A settled configuration owner.
function M.settled_owner() return { pending = function() return false end } end

--- The events that end every request's authority: a configuration change, then a shutdown.
M.CLOSINGS = {
	function(world) world.engine.acquire_configuration(M.settled_owner()) end,
	function(world) world.engine.shutdown_runtime() end,
}

return M
