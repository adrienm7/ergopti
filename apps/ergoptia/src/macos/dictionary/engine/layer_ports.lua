--- dictionary/engine/layer_ports.lua

--- ==============================================================================
--- MODULE: Dictionary Layer, Ports Of The Running Driver (macOS)
--- DESCRIPTION:
--- What dictionary_layer.lua takes from Hammerspoon and from the rest of the driver: its
--- files, timers and application in front, the word engine and the learned words.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "dictionary.start"

--- The ports of the running driver.
--- @return table
function M.production()
	local Paths = require("core.fs.engine.paths")
	local TimerScheduler = require("core.events.timer_scheduler")
	local FileSystem = require("core.fs.adapters.file_system")
	local FrontApplication = require("hotstrings.adapters.front_application")
	return {
		data_dir = assert(Paths.shared("dictionary/data"), "the shared tree is unreachable"),
		read_file = FileSystem.read,
		after = TimerScheduler.after,
		cancel = TimerScheduler.cancel,
		now_ns = TimerScheduler.now_ns,
		-- The same monotonic clock as now_ns, read in milliseconds by its owner.
		elapsed_ms = require("metrics.engine.perf.hotpath_profiler").elapsed_ms,
		front = { read = FrontApplication.frontmost_identity, watch = FrontApplication.watch },
		-- "field": an ordinary field, read for sure, in no private window nor password manager.
		learnable = function()
			return require("hotstrings.engine.expander.utils").text_automation_state() == "field"
		end,
		start_words = function()
			local Words = require("dictionary.engine.word_owner")
			Words.init(require("dictionary.engine.word_downloads").ports(Paths.shared("dictionary/data")))
			return Words
		end,
	}
end

--- Starts the words the user types often, whatever the switches of the layer: their page lists them.
local function start_learned()
	local FileSystem = require("core.fs.adapters.file_system")
	local Learned = require("dictionary.engine.learned_owner")
	local folder = require("core.fs.engine.paths").shared("dictionary/data")
	local constants = require("core.text.engine.toml_codec.codec").decode(
		assert(FileSystem.read(folder .. "/constants.toml"), "constants.toml missing"))
	Learned.init(require("dictionary.engine.learned_ports").ports(
		require("dictionary.engine.charset").load(folder .. "/charset.txt", FileSystem.read), constants.learned))
	Learned.follow(function(word, kept)
		if not kept then require("dictionary.engine.dictionary_layer").forgotten(word) end
	end)
end

--- The driver is ready: the layer may load, and the learned words are read on a timer turn of their own.
function M.mark_ready()
	require("dictionary.engine.dictionary_layer").mark_ready()
	require("core.events.timer_scheduler").after(0, function()
		local started, failure = xpcall(start_learned, debug.traceback)
		if not started then Logger.error(LOG, "The learned words were not started: %s.", tostring(failure)) end
	end)
end

return M
