--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_model_offer_window.lua

--- ==============================================================================
--- MODULE: The Reset Window Of The Missing-Model Dialog
--- DESCRIPTION:
--- The dialog's focus restoration may reset the engine once without revoking
--- the consent; the window for that reset closes when the dialog reports it is
--- done, whether or not a reset happened in it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local OK = { ok = true }
local MISSING = { reason = "model_missing", model = "m", base_url = World.ORIGIN }

World.it("closes the window of the dialog's reset when the dialog is done", { world = { vision_config = nil } },
	function(w)
		w.ports.capture_screen = function(_, _, on_done)
			w.finish_capture = on_done
			return { path = "/nonexistent/x.png", cancel = function() end, discard = function() return true end }
		end
		w.engine.init(w.ports)
		local seen = {}
		w.on.model_offer = function(_, options)
			seen.before_dialog = options.current()
			options.modal_observer("before", OK)
			options.modal_observer("after", OK)
			seen.after_dialog = options.current()
			w.engine.cancel()
			seen.after_reset = options.current()
			return true, true
		end
		local Writer = require("core.text.engine.toml_codec.writer")
		local read = Writer.read_classified
		Writer.read_classified = function(path, ...)
			if path == "/nonexistent/x.png" then return "pixels", "ok" end
			return read(path, ...)
		end
		local ok, err = pcall(function()
			helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
			w.finish_capture({ status = "ok", scaled = true })
			w.vision_sends[1].done(nil, MISSING)
		end)
		Writer.read_classified = read
		if not ok then error(err, 0) end
		helpers.assert_eq(seen, { before_dialog = true, after_dialog = true, after_reset = false })
	end)
