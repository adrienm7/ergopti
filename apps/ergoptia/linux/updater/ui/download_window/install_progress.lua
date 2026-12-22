--- updater/ui/download_window/install_progress.lua

--- ==============================================================================
--- MODULE: Install Progress Window (Linux)
--- DESCRIPTION:
--- One install shown in the shared download page under an install kind
--- (python_install, ollama_install): the bytes its download received, its
--- current step and its outcome. The page words the bytes
--- (_shared/ui/transfer_progress.js), so an install looks the same as on the
--- other systems.
---
--- FEATURES & RATIONALE:
--- 1. Frames are paced by ui.download_progress_frame_ms: a transfer reports
---    each received chunk, and the page needs a few frames a second.
--- 2. A refused window never stops the install: the caller goes on unseen and
---    its own failure notice still names the cause.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local I18n = require("core.i18n.engine.i18n")

local LOG = "download_window.install_progress"

--- Opens the window of one install.
--- @param kind string An install kind of updater/ui/download_window/bridge.lua.
--- @param label string What is installed, shown under the title.
--- @param step_key string Locale key of the first step.
--- @return table|nil port { transfer(done, total), step(key), finished(ok, message, failure_receipt) }
function M.open(kind, label, step_key)
	local DownloadWindow = require("updater.ui.download_window.bridge")
	local Monotonic = require("core.logger.engine.monotonic")
	local frame_ms = require("core.timing.engine.timings").ms("ui", "download_progress_frame_ms")
	local session = DownloadWindow.show({ kind = kind, label = label })
	if session == nil then
		Logger.error(LOG, "The %s window did not open; the install goes on without it.", kind)
		return nil
	end
	local step, last_frame = I18n.get(step_key), nil
	DownloadWindow.update(session, nil, step)
	local port = {}
	--- Shows the bytes received so far, at most one frame per interval.
	function port.transfer(done, total)
		local now = Monotonic.now_ms()
		if last_frame ~= nil and now - last_frame < frame_ms and done < total then return end
		last_frame = now
		DownloadWindow.update(session, math.floor(done * 100 / total), step, nil,
			{ done = math.floor(done), total = math.floor(total) })
	end
	--- Names the step now running.
	function port.step(key)
		step = I18n.get(key)
		DownloadWindow.update(session, nil, step)
	end
	--- Settles the window with the outcome's text and, for a failed transfer,
	--- its typed native receipt: the page classifies it with the managed-network
	--- contract, so a missing network is named instead of an unknown cause.
	--- @param ok boolean
	--- @param message string
	--- @param failure_receipt table|nil The failed transfer's receipt.
	function port.finished(ok, message, failure_receipt)
		DownloadWindow.complete(session, ok == true, message, failure_receipt)
	end
	return port
end

return M
