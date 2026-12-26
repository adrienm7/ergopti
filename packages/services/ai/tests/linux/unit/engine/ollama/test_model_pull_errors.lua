--- tests/unit/ai/engine/ollama/test_model_pull_errors.lua

--- ==============================================================================
--- MODULE: Linux Ollama Model Pull Error Tests
--- DESCRIPTION:
--- Proves how a pull Ollama refuses is classed, retried and told: the shared
--- error classes Windows and macOS read, the one retry a digest mismatch gets,
--- and the message and log level of a full disk and of a missing network.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.model_download_fixture")
local Json = require("core.text.engine.json")
local CORPUS = helpers.driver_root() .. "/../_shared/tests/corpus/llm/ollama_pull_error_vectors.json"

local function error_frame(message)
	return Json.encode({ error = message }) .. "\n"
end

-- OLL-01 (2026-11-20 managed Ollama campaign): Windows and macOS pull a
-- digest-mismatched model once more, since Ollama has already removed the bad
-- layer, then name the mismatch; Linux failed at once with a generic message.
helpers.describe("Ollama model download: shared pull error classes (OLL-01)", function()
	helpers.it("ollama-pull-error-vectors: classes every shared vector as Windows does", function()
		Fixture.run(function(Download)
			local handle = assert(io.open(CORPUS, "rb"))
			local corpus = Json.decode(handle:read("*a"))
			handle:close()
			helpers.assert_true(#corpus.cases > 0, "the corpus names its cases")
			for _, case in ipairs(corpus.cases) do
				helpers.assert_eq(Download.error_class(case.message), case.class, case.id)
			end
			helpers.assert_eq(Download.error_class(""), nil, "no message names no class")
		end)
	end)

	helpers.it("ollama-digest-mismatch: a digest mismatch is pulled once more in the same window", function()
		Fixture.run(function(Download, transport, window)
			local done = nil
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B",
				function(succeeded) done = succeeded end))
			transport.starts[1].on_chunk(error_frame("digest mismatch, file must be downloaded again: want sha256:a, got sha256:b"))
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(#transport.starts, 2, "the mismatched pull is dispatched once more")
			helpers.assert_eq(#window.completions, 0, "the window stays open on the retry")
			helpers.assert_eq(Download.is_active(), true)
			transport.starts[2].on_chunk('{"status":"success"}\n')
			transport.starts[2].on_done({ ok = true })
			helpers.assert_eq(window.completions[1][2], true)
			helpers.assert_eq(done, true)
		end)
	end)

	helpers.it("ollama-digest-mismatch: a second digest mismatch names itself", function()
		Fixture.run(function(Download, transport, window)
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			for index = 1, 2 do
				transport.starts[index].on_chunk(error_frame("digest mismatch, file must be downloaded again"))
				transport.starts[index].on_done({ ok = true })
			end
			helpers.assert_eq(#transport.starts, 2, "one retry only")
			helpers.assert_eq(window.completions[1][2], false)
			helpers.assert_eq(window.completions[1][3],
				string.format(require("core.i18n.engine.i18n").get("ollama.digest_mismatch"), "qwen:2b"))
		end)
	end)

	helpers.it("ollama-digest-mismatch: another pull error is not retried", function()
		Fixture.run(function(Download, transport, window)
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk(error_frame("write: no space left on device"))
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(#transport.starts, 1, "only a digest mismatch removed the layer it would download again")
			helpers.assert_eq(window.completions[1][2], false)
		end)
	end)
end)

helpers.describe("Ollama model download: the presentation of a pull error (OLL-14)", function()
	-- OLL-14: a pull that filled the disk showed the generic « Download failed ».
	helpers.it("ollama-pull-disk-full: a pull that fills the disk names the full disk", function()
		local I18n = require("core.i18n.engine.i18n")
		for _, text in ipairs({ "write /models/blobs/sha256-a-partial: no space left on device",
			"write C:\\models\\blobs\\sha256-a-partial: There is not enough space on the disk." }) do
			Fixture.run(function(Download, transport, window)
				helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
				transport.starts[1].on_chunk(error_frame(text))
				transport.starts[1].on_done({ ok = true })
				helpers.assert_eq(window.completions[1][2], false)
				helpers.assert_eq(window.completions[1][3], string.format(I18n.get("ollama.pull_error.disk_full"), "qwen:2b"), text)
				helpers.assert_true(window.completions[1][3] ~= I18n.get("menu.llm.download_failed"), "not the generic failure")
			end)
		end
	end)

	-- Maintainer report 2026-12-18: a model pull on an offline PC logged an ERROR
	-- although nothing had failed. Ollama's "no such host" names the missing
	-- network in the window the user opened, logged at INFO.
	for _, case in ipairs({
		{ text = 'pull model manifest: Get "https://registry.ollama.ai/v2/library/qwen/manifests/2b": dial tcp: lookup registry.ollama.ai: no such host',
			key = "ollama.pull_error.offline", level = "info" },
		{ text = "write /models/blobs/sha256-a-partial: no space left on device", key = "ollama.pull_error.disk_full", level = "error" },
	}) do
		helpers.it("ollama-pull-offline: a pull failing as " .. case.key .. " is logged at " .. case.level, function()
			local I18n = require("core.i18n.engine.i18n")
			local real_logger = require("core.logger.engine.shim")
			local seen = { info = {}, error = {} }
			Fixture.replace("core.logger.engine.shim", setmetatable({
				info = function(_, template, ...) seen.info[#seen.info + 1] = string.format(template, ...) end,
				error = function(_, template, ...) seen.error[#seen.error + 1] = string.format(template, ...) end,
			}, { __index = real_logger }))
			Fixture.run(function(Download, transport, window)
				helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
				transport.starts[1].on_chunk(error_frame(case.text))
				transport.starts[1].on_done({ ok = true })
				helpers.assert_eq(#transport.starts, 1, "the pull is not retried")
				helpers.assert_eq(window.completions[1][2], false)
				helpers.assert_eq(window.completions[1][3], string.format(I18n.get(case.key), "qwen:2b"))
				local function logged(lines)
					for _, line in ipairs(lines) do
						if line:find("The Ollama pull of 'qwen:2b' failed as", 1, true) then return true end
					end
					return false
				end
				helpers.assert_eq(logged(seen.info), case.level == "info", "a missing network is logged at INFO")
				helpers.assert_eq(logged(seen.error), case.level == "error", "only a fault is an ERROR")
			end)
		end)
	end

	helpers.it("ollama-pull-disk-full: another pull error keeps the generic failure", function()
		Fixture.run(function(Download, transport, window)
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk(error_frame("pull model manifest: read: connection reset by peer"))
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(window.completions[1][3], require("core.i18n.engine.i18n").get("menu.llm.download_failed"))
		end)
	end)

	-- OLL-02: the ceiling is the shared registry's, which Windows reads too.
	helpers.it("ollama-model-pull-ceiling: the pull ceiling comes from the timing registry", function()
		Fixture.run(function(Download, transport)
			local Timings = require("core.timing.engine.timings")
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			helpers.assert_eq(transport.starts[1].opts.timeout_ms, Timings.ms("llm", "ollama_model_pull_timeout_ms"))
			helpers.assert_true(Timings.ms("llm", "ollama_model_pull_timeout_ms")
				> Timings.ms("llm", "dependency_bootstrap_timeout_ms"), "a pull may outlast the install budget")
		end)
	end)
end)
