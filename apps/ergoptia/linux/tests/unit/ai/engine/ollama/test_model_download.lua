--- tests/unit/ai/engine/ollama/test_model_download.lua

--- ==============================================================================
--- MODULE: Linux Ollama Model Download Tests
--- DESCRIPTION:
--- Proves streamed progress, terminal selection, retry ownership, and exact
--- cancellation without a network connection or a real WebKit window.
--- ==============================================================================

local helpers = require("tests.helpers")

local held = {}

local function replace(name, value)
	held[name] = package.loaded[name] or false
	package.loaded[name] = value
end

local function restore()
	for name, value in pairs(held) do package.loaded[name] = value ~= false and value or nil end
	held = {}
	package.loaded["ai.engine.local_servers.model_download"] = nil
end

local function load_fixture()
	local transport = { starts = {}, cancels = {} }
	local window = { updates = {}, completions = {}, session = 11 }
	local shown = nil
	-- The real bridge: a fake that accepted any operation hid that the real one
	-- knew no "pull", so every download failed before reaching Ollama.
	package.loaded["ai.engine.bridge"] = nil
	replace("core.network.adapters.http_client", {
		postStream = function(url, headers, body, opts, on_chunk, on_done)
			transport.starts[#transport.starts + 1] = {
				url = url, headers = headers, body = body, opts = opts,
				on_chunk = on_chunk, on_done = on_done,
			}
			return true
		end,
		cancel = function(owner)
			transport.cancels[#transport.cancels + 1] = owner
			return true
		end,
	})
	transport.owned_http = {}
	require("tests.support.owned_http_fixture").attach(package.loaded["core.network.adapters.http_client"], transport.owned_http)
	replace("updater.ui.download_window.bridge", {
		-- The real window refuses a session without a known kind; a model pull
		-- must name its own
		show = function(opts)
			shown = opts
			if window.during_show then window.during_show() end
			if opts.kind ~= "ollama_model" then return nil end
			return window.session
		end,
		update = function(...)
			window.updates[#window.updates + 1] = { ... }
			return true
		end,
		complete = function(...)
			if window.during_complete then window.during_complete() end
			if window.complete_refused or window.host_closed then return false end
			window.completions[#window.completions + 1] = { ... }
			return true
		end,
		focus = function(session_id) return session_id == window.session end,
		session_id = function() return window.session end,
		retire = function(session_id)
			window.retire_calls = (window.retire_calls or 0) + 1
			window.retired_session = session_id
			return not window.retire_refused and session_id == window.session
		end,
	})
	package.loaded["ai.engine.local_servers.model_download"] = nil
	return require("ai.engine.local_servers.model_download"), transport, window, function() return shown end
end

helpers.describe("Ollama model download: streaming transaction", function()
	helpers.it("linux-model-pull-retry-retirement: successful pulls refuse retained retry callbacks", function()
		local Download, transport, window, shown = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk('{"status":"success"}\n')
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(window.completions[1][2], true)
			helpers.assert_eq(shown().on_retry(), false, "success retires retry authorization")
			helpers.assert_eq(#transport.starts, 1, "a stale callback cannot dispatch another pull")
			helpers.assert_eq(Download.is_active(), false)
		end, debug.traceback)
		restore()
		if not ok then error(err) end
	end)

	helpers.it("parses split NDJSON progress and settles only after Ollama success", function()
		local Download, transport, window = load_fixture()
		local completed = nil
		helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B",
			function(ok, tag) completed = { ok = ok, tag = tag } end))
		helpers.assert_eq(#transport.starts, 1)
		helpers.assert_eq(transport.starts[1].url, "http://127.0.0.1:11434/api/pull")
		transport.starts[1].on_chunk('{"status":"pulling","completed":25,')
		transport.starts[1].on_chunk('"total":100}\n{"status":"success"}\n')
		transport.starts[1].on_done({ ok = true })
		helpers.assert_true(#window.updates >= 1)
		helpers.assert_eq(window.updates[1][2], 25)
		helpers.assert_eq(window.completions[1][1], window.session)
		helpers.assert_eq(window.completions[1][2], true)
		helpers.assert_eq(completed, { ok = true, tag = "qwen:2b" })
		restore()
	end)

	helpers.it("(model-selector-progress) tells the page each new whole percentage, then the end", function()
		local Download, transport = load_fixture()
		local told = {}
		local ok, err = xpcall(function()
			Download.set_progress_listener(function(tag, percent) told[#told + 1] = tag .. ":" .. tostring(percent) end)
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk('{"status":"pulling","completed":25,"total":100}\n')
			transport.starts[1].on_chunk('{"status":"pulling","completed":255,"total":1000}\n')
			transport.starts[1].on_chunk('{"status":"pulling manifest"}\n')
			transport.starts[1].on_chunk('{"status":"pulling","completed":426,"total":1000}\n{"status":"success"}\n')
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(table.concat(told, ","), "qwen:2b:25,qwen:2b:42,qwen:2b:nil",
				"a repeated whole percentage or a frame without one is not told; the end is")
		end, debug.traceback)
		Download.set_progress_listener(nil)
		restore()
		if not ok then error(err) end
	end)

	helpers.it("(linux-pull-layer-sum) the bar counts every layer and never drops after the weights", function()
		local Download, transport, window = load_fixture()
		local told = {}
		local ok, err = xpcall(function()
			Download.set_progress_listener(function(_, percent) told[#told + 1] = tostring(percent) end)
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			local frame = function(digest, completed, total)
				transport.starts[1].on_chunk(string.format(
					'{"status":"pulling %s","digest":"%s","completed":%d,"total":%d}\n', digest, digest, completed, total))
			end
			frame("sha256:weights", 0, 900)
			frame("sha256:weights", 450, 900)
			frame("sha256:weights", 900, 900)
			-- The template layer starts from zero after the weights.
			frame("sha256:template", 0, 100)
			frame("sha256:template", 100, 100)
			transport.starts[1].on_chunk('{"status":"success"}\n')
			transport.starts[1].on_done({ ok = true })
			local shown = {}
			for _, update in ipairs(window.updates) do
				if update[2] ~= nil then shown[#shown + 1] = tostring(math.floor(update[2])) end
			end
			helpers.assert_eq(table.concat(shown, ","), "0,50,100,100,100",
				"the window's percentage is the pull's, summed over its layers, never lower")
			helpers.assert_eq(table.concat(told, ","), "0,50,100,nil")
		end, debug.traceback)
		Download.set_progress_listener(nil)
		restore()
		if not ok then error(err) end
	end)

	helpers.it("(linux-pull-transfer) the window receives the pull's bytes, not only its percentage", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk('{"status":"pulling w","digest":"w","completed":300,"total":900}\n')
			transport.starts[1].on_chunk('{"status":"pulling t","digest":"t","completed":50,"total":100}\n')
			local first, second = window.updates[1][5], window.updates[2][5]
			helpers.assert_eq(first, { done = 300, total = 900 }, "the bytes of the first layer")
			helpers.assert_eq(second, { done = 350, total = 1000 }, "the bytes summed over the layers")
		end, debug.traceback)
		restore()
		if not ok then error(err) end
	end)

	helpers.it("keeps oversized progress finite and bounded for both views", function()
		local Download, transport, window = load_fixture()
		local told = {}
		local ok, err = xpcall(function()
			Download.set_progress_listener(function(_, percent) told[#told + 1] = percent end)
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			-- Numeric strings count; the bar never goes back, so they come first.
			transport.starts[1].on_chunk('{"status":"pulling","completed":"25","total":"100"}\n')
			helpers.assert_eq(told[1], 25)
			helpers.assert_eq(window.updates[1][2], 25)
			transport.starts[1].on_chunk('{"status":"pulling","completed":1e308,"total":1e308}\n')
			helpers.assert_eq(told[2], 100)
			helpers.assert_eq(window.updates[2][2], 100)
			transport.starts[1].on_chunk('{"status":"pulling","completed":1e309,"total":1e309}\n')
			transport.starts[1].on_chunk('{"status":"pulling","completed":-1,"total":100}\n')
			helpers.assert_eq(#told, 2)
			helpers.assert_eq(window.updates[3][2], nil)
			helpers.assert_eq(window.updates[4][2], nil)
		end, debug.traceback)
		Download.set_progress_listener(nil)
		restore()
		if not ok then error(err) end
	end)


	helpers.it("discards an oversized streamed frame and resumes on the next line", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk('{"status":"success","padding":"' .. string.rep("x", 1024 * 1024) )
			transport.starts[1].on_chunk('"}\n{"status":"pulling","completed":25,"total":100}\n')
			helpers.assert_eq(window.updates[#window.updates][2], 25)
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(window.completions[1][2], false, "discarded oversized success cannot authorize completion")
		end, debug.traceback)
		restore()
		if not ok then error(err) end
	end)


	helpers.it("admits exactly one MiB with split CRLF framing", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			local prefix, suffix = '{"status":"success","padding":"', '"}'
			local exact = prefix .. string.rep("x", 1024 * 1024 - #prefix - #suffix) .. suffix
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk(exact .. "\r")
			transport.starts[1].on_chunk("\n")
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(window.completions[1][2], true)
		end, debug.traceback)
		restore()
		if not ok then error(err) end
	end)

	helpers.it("rejects oversized EOF and resets discard on retry", function()
		local Download, transport, window, shown = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk(string.rep("x", 1024 * 1024))
			transport.starts[1].on_chunk("x")
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(window.completions[1][2], false)
			helpers.assert_true(shown().on_retry())
			transport.starts[2].on_chunk('{"status":"success"}\r\n')
			transport.starts[2].on_done({ ok = true })
			helpers.assert_eq(window.completions[2][2], true)
		end, debug.traceback)
		restore()
		if not ok then error(err) end
	end)


	helpers.it("does not admit an extra carriage return without its newline at EOF", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			local prefix, suffix = '{"status":"success","padding":"', '"}'
			local exact = prefix .. string.rep("x", 1024 * 1024 - #prefix - #suffix) .. suffix
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk(exact .. "\r")
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(window.completions[1][2], false)
		end, debug.traceback)
		restore()
		if not ok then error(err) end
	end)

	helpers.it("does not report success after an oversized frame hid a possible error", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk(string.rep("x", 1024 * 1024 + 1) .. '\n{"status":"success"}\n')
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(window.completions[1][2], false)
		end, debug.traceback)
		restore()
		if not ok then error(err) end
	end)

	helpers.it("keeps a failed request retryable and cancels only its named owner", function()
		local Download, transport, window, shown = load_fixture()
		helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
		transport.starts[1].on_done({ ok = false, error = "offline" })
		helpers.assert_eq(window.completions[1][2], false)
		helpers.assert_true(shown().on_retry())
		helpers.assert_eq(#transport.starts, 2)
		helpers.assert_true(shown().on_cancel())
		helpers.assert_eq(transport.cancels[1], "ollama_model_pull")
		helpers.assert_eq(Download.is_active(), false)
		restore()
	end)
end)

helpers.describe("Ollama model download: post-window consent admission", function()
	helpers.it("rechecks the requesting owner after progress UI before actual HTTP dispatch", function()
		local Download, transport, window = load_fixture()
		local current = true
		local Window = package.loaded["updater.ui.download_window.bridge"]
		local original_show = Window.show
		Window.show = function(opts)
			local session = original_show(opts)
			current = false
			return session
		end
		local ok, err = xpcall(function()
			helpers.assert_eq(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B", nil,
				function() return current end), false, "a reentrant native UI lifecycle change must refuse launch")
			helpers.assert_eq(#transport.starts, 0, "the existing real owner never dispatches /api/pull")
			helpers.assert_eq(#window.completions, 1, "the native progress session settles its refusal")
			helpers.assert_eq(window.completions[1][2], false)
			helpers.assert_eq(Download.is_active(), false)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("shared model catalogue projection", function()
	helpers.it("derives Ollama runtime tags and keeps active/install identities coherent", function()
		local Catalogue = require("ai.engine.local_servers.model_catalogue")
		local source = { {
			label = "Provider",
			families = { {
				label = "Family",
				models = { {
					name = "Display 750M",
					type = "completion",
					parameters = { total = "750M", active = "250M" },
					hardware_requirements = { ollama = { ram_gb = 2 } },
					capabilities = { speed_tok_s = 50 },
					urls = {
						ollama = "https://ollama.com/library/display:750m",
						hf = "https://huggingface.co/example/display",
					},
				} },
			} },
		} }
		local payload = Catalogue.build(source, "ollama", "display:750m",
			function(_display, runtime) return runtime == "display:750m" end)
		helpers.assert_eq(payload.active, "Display 750M")
		helpers.assert_eq(payload.models[1].runtime_name, "display:750m")
		helpers.assert_eq(payload.models[1].params_b, 0.75)
		helpers.assert_eq(payload.models[1].active_b, 0.25)
		helpers.assert_true(payload.models[1].installed)
	end)
end)

helpers.describe("model pull retains exact creator and native settlement debt", function()
	helpers.it("owned model termination acceptance waits for real cleanup ACK", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			transport.owned_http.settled = false
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			helpers.assert_eq(Download.shutdown(), false)
			helpers.assert_eq(#transport.cancels, 1)
			helpers.assert_eq(window.retire_calls, nil, "session retirement waits creator and transport proof")
			helpers.assert_eq(Download.start("http://127.0.0.1:11434", "other:2b", "Other"), false)
			transport.owned_http.operations[1]:acknowledge()
			helpers.assert_true(Download.shutdown())
			helpers.assert_eq(window.retired_session, 11)
			helpers.assert_eq(window.retire_calls, 1)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("logical model completion keeps its native cleanup debt through shutdown", function()
		local Download, transport = load_fixture()
		local ok, err = xpcall(function()
			transport.owned_http.settled = false
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk('{"status":"success"}\n')
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(Download.is_active(), false, "logical job may complete while native closes remain")
			helpers.assert_eq(Download.shutdown(), false)
			transport.owned_http.operations[1]:acknowledge()
			helpers.assert_true(Download.shutdown())
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("model window creator reserves cancellation before its exact session returns", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			window.during_show = function() window.shutdown_during_show = Download.shutdown() end
			helpers.assert_eq(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"), false)
			helpers.assert_eq(window.shutdown_during_show, false)
			helpers.assert_eq(#transport.starts, 0)
			helpers.assert_eq(window.retired_session, 11)
			helpers.assert_eq(window.retire_calls, 1)
			helpers.assert_true(Download.shutdown())
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("model HTTP creator cannot outlive terminal source revocation", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			transport.owned_http.during_create = function()
				transport.shutdown_during_create = Download.shutdown()
			end
			helpers.assert_eq(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"), false)
			helpers.assert_eq(transport.shutdown_during_create, false)
			helpers.assert_eq(#transport.starts, 0)
			helpers.assert_eq(window.retired_session, 11)
			helpers.assert_true(Download.shutdown())
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("model JSON creator retains cancellation until preparation unwinds", function()
		local Download, transport, window = load_fixture()
		local json = require("core.text.engine.json")
		local encode = json.encode
		json.encode = function(value)
			transport.shutdown_during_encode = Download.shutdown()
			return encode(value)
		end
		local ok, err = xpcall(function()
			helpers.assert_eq(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"), false)
			helpers.assert_eq(transport.shutdown_during_encode, false)
			helpers.assert_eq(#transport.starts, 0)
			helpers.assert_eq(window.retired_session, 11)
			helpers.assert_true(Download.shutdown())
		end, debug.traceback)
		json.encode = encode
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("unknown model HTTP acquisition never fabricates absence or cleanup ACK", function()
		local Download, transport = load_fixture()
		local ok, err = xpcall(function()
			transport.owned_http.during_create = function() error("unknown native constructor acquisition") end
			helpers.assert_eq(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"), false)
			helpers.assert_eq(Download.shutdown(), false)
			helpers.assert_eq(Download.start("http://127.0.0.1:11434", "other:2b", "Other"), false)
			helpers.assert_eq(#transport.starts, 0)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("model source withdrawal and exact progress namespace", function()
	helpers.it("stale model settlement suppresses publication and releases its old namespace", function()
		local Download, transport, window = load_fixture()
		local allowed = true
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B", nil,
				function() return allowed end))
			allowed = false
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(#window.completions, 1)
			helpers.assert_eq(window.completions[1][2], false)
			helpers.assert_eq(window.completions[1][3], require("core.i18n.engine.i18n").get("ollama.download_cancelled"))
			helpers.assert_eq(Download.is_active(), false)
			helpers.assert_eq(window.retired_session, 11)
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "other:2b", "Other"))
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("known source withdrawal during model window construction retires only returned session", function()
		local Download, transport, window = load_fixture()
		local allowed = true
		local ok, err = xpcall(function()
			window.during_show = function() allowed = false end
			helpers.assert_eq(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B", nil,
				function() return allowed end), false)
			helpers.assert_eq(#transport.starts, 0)
			helpers.assert_eq(Download.is_active(), false)
			helpers.assert_eq(window.retired_session, 11)
			helpers.assert_true(Download.shutdown())
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("superseding model progress serial never retires the foreign current session", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			window.session = 17
			helpers.assert_true(Download.shutdown())
			helpers.assert_eq(window.retire_calls, nil, "the foreign namespace receives no retirement call")
			helpers.assert_eq(window.session, 17)
			helpers.assert_eq(Download.is_active(), false)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("malformed model progress serial is refused rather than classified absent", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			window.session = "unclassified"
			helpers.assert_eq(Download.shutdown(), false)
			helpers.assert_eq(window.retire_calls, nil)
			window.session = 11
			helpers.assert_true(Download.shutdown())
			helpers.assert_eq(window.retired_session, 11)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("same model progress serial with refused retirement retains exact owner", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			window.retire_refused = true
			helpers.assert_eq(Download.shutdown(), false)
			helpers.assert_true(Download.is_active())
			window.retire_refused = false
			helpers.assert_true(Download.shutdown())
			helpers.assert_eq(window.retired_session, 11)
			helpers.assert_eq(Download.is_active(), false)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)
end)


helpers.describe("model preparation failure after source withdrawal", function()
	helpers.it("withdrawn model consent with encode error retires known old UI without HTTP", function()
		local Download, transport, window = load_fixture()
		local json, allowed = require("core.text.engine.json"), true
		local encode = json.encode
		json.encode = function() allowed = false; error("controlled preparation error") end
		local ok, err = xpcall(function()
			helpers.assert_eq(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B", nil,
				function() return allowed end), false)
			helpers.assert_eq(#transport.starts, 0)
			helpers.assert_eq(#window.completions, 1)
			helpers.assert_eq(window.completions[1][2], false)
			helpers.assert_eq(window.completions[1][3], require("core.i18n.engine.i18n").get("ollama.download_cancelled"))
			helpers.assert_eq(Download.is_active(), false)
			helpers.assert_eq(window.retired_session, 11)
			helpers.assert_true(Download.shutdown())
		end, debug.traceback)
		json.encode = encode
		restore()
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("model cancellation namespace publication", function()
	helpers.it("refused cancellation UI retains exact settled owner until visible ACK", function()
		local Download, transport, window, shown = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			window.complete_refused = true
			helpers.assert_eq(Download.shutdown(), false)
			helpers.assert_eq(shown().classify_failure(), false, "cancelled cleanup cannot classify a server failure")
			helpers.assert_true(Download.is_active())
			helpers.assert_eq(window.retire_calls, nil)
			window.complete_refused = false
			helpers.assert_true(Download.shutdown())
			helpers.assert_eq(window.completions[1][2], false)
			helpers.assert_eq(window.completions[1][3], require("core.i18n.engine.i18n").get("ollama.download_cancelled"))
			helpers.assert_eq(window.retired_session, 11)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("cancelled UI callback cannot acknowledge or retire a superseding progress session", function()
		local Download, transport, window = load_fixture()
		local nested
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			window.during_complete = function()
				nested = Download.shutdown()
				window.session = 17
			end
			helpers.assert_true(Download.shutdown())
			helpers.assert_eq(nested, false, "UI constructor frame has not unwound")
			helpers.assert_eq(window.retire_calls, nil)
			helpers.assert_eq(window.session, 17)
			helpers.assert_eq(Download.is_active(), false)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)
end)

helpers.describe("actual daemon keeps model host until physical retirement", function()
	local function daemon_registry(prediction, webviews, state)
		local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
		local text = file:read("*a"); file:close()
		local capture = assert(text:match("(local shutdown_runtime = prediction_engine and prediction_engine%.shutdown_runtime.-)\nlocal shutdown = ShutdownCoordinator"))
		local registry = assert(text:match("local shutdown = ShutdownCoordinator%.new%(%{(.-)\n%}%)[\r\n]"))
		local env = setmetatable({
			privacy_owners = {},
			keystats = { stop = function() return true end },
			ShutdownCoordinator = require("core.lifecycle.engine.shutdown.coordinator"), prediction_engine = prediction,
			webview_manager = webviews, dyn_hotstrings = false, updater = false, file_watchers = false,
			process_lifecycle = false, secure_field_detector = false, metrics = false,
			tooltip_preview = false, gestures = false, input_capture_gate = false,
			package = { loaded = {} }, require = function() return { cleanup = function() end, flush = function() end } end,
			TimerScheduler = { cancelAll = function() return true end }, Logger = { warn = function() end },
			keyboard_hook = { isRunning = function() return false end, stop = function() end, emergency_stop = function() end },
			event_loop = { stop = function() state.loops = state.loops + 1 end },
		}, { __index = _G })
		local body = capture .. "\nreturn ShutdownCoordinator.new({" .. registry .. "\n})"
		local compiled, why
		if setfenv then compiled, why = loadstring(body, "actual daemon model host order"); if compiled then setfenv(compiled, env) end
		else compiled, why = load(body, "actual daemon model host order", "t", env) end
		assert(compiled, why)
		return compiled()
	end

	helpers.it("actual model Complete and Retire precede host teardown after independent HTTP ACK", function()
		local Download, transport, window = load_fixture()
		local state = { loops = 0, hosts = 0 }
		local ok, err = xpcall(function()
			transport.owned_http.settled = false
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			local webviews = { shutdown = function()
				state.hosts = state.hosts + 1
				state.completed, state.retired = #window.completions, window.retired_session
				window.host_closed = true
				return true
			end }
			local coordinator = daemon_registry({ shutdown_runtime = Download.shutdown, cancel = function() end }, webviews, state)
			helpers.assert_true(coordinator.request("terminal model shutdown"))
			helpers.assert_true(coordinator.is_pending())
			helpers.assert_eq(state.hosts, 0)
			helpers.assert_eq(state.loops, 0)
			helpers.assert_eq(coordinator.poll(), false)
			webviews.shutdown = function() state.foreign = true end
			transport.owned_http.operations[1]:acknowledge()
			helpers.assert_true(coordinator.poll())
			helpers.assert_eq(state.completed, 1, "known cancellation completed before host destruction")
			helpers.assert_eq(state.retired, 11, "old namespace retired before host destruction")
			helpers.assert_eq(state.hosts, 1)
			helpers.assert_eq(state.foreign, nil, "host callback captured before retained polling")
			helpers.assert_eq(state.loops, 1)
			helpers.assert_true(coordinator.poll())
			helpers.assert_eq(state.hosts, 1)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("actual daemon without an AI owner retains its ordinary host teardown", function()
		local state = { loops = 0, hosts = 0 }
		local coordinator = daemon_registry(false, { shutdown = function() state.hosts = state.hosts + 1; return true end }, state)
		helpers.assert_true(coordinator.request("no optional AI module"))
		helpers.assert_eq(state.hosts, 1)
		helpers.assert_eq(state.loops, 1)
		helpers.assert_eq(coordinator.is_pending(), false)
	end)
end)


helpers.describe("model download: exact requester retirement continuation", function()
	helpers.it("linux-model-consent-continuation: cancellation notifies only after retained transport settlement", function()
		local Download, transport = load_fixture()
		local retired = 0
		transport.owned_http.settled = false
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen", nil,
				function() return true end, function() retired = retired + 1 end))
			helpers.assert_eq(Download.cancel(), false)
			helpers.assert_eq(retired, 0, "Accepted cancel is not actual retirement.")
			transport.owned_http.operations[1]:acknowledge()
			helpers.assert_eq(retired, 1)
			helpers.assert_true(Download.cancel())
			helpers.assert_eq(retired, 1, "One holder receives exactly one retirement notification.")
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("linux-model-consent-continuation: failed pull retains consent for the exact guarded retry", function()
		local Download, transport, window, shown = load_fixture()
		local retired, done = 0, nil
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen",
				function(value) done = value end, function() return true end, function() retired = retired + 1 end))
			transport.starts[1].on_done({ ok = false })
			helpers.assert_eq(done, false)
			helpers.assert_eq(retired, 0, "A failed but retryable request is still its consent holder.")
			helpers.assert_true(shown().on_retry())
			helpers.assert_eq(#transport.starts, 2)
			helpers.assert_eq(transport.starts[2].url, "http://127.0.0.1:11434/api/pull")
			helpers.assert_true(Download.cancel())
			helpers.assert_eq(retired, 1)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("(proxy-auth-relay) a refused sign-in refuses the pull with the relay's message, and its retry", function()
		local State = require("ai.engine.ollama.install_state")
		local ok, err = xpcall(function()
			State._reset()
			State.note_repair({ ok = true, origin = "http://127.0.0.1:11434", relay_refusal = "sign_in_rejected" })
			local Download, transport, window, shown = load_fixture()
			local finished = nil
			Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen", function(done) finished = done end)
			helpers.assert_eq(#transport.starts, 0, "the daemon is never asked to fetch")
			helpers.assert_eq(window.completions[1][2], false)
			helpers.assert_eq(window.completions[1][3], require("core.i18n.engine.i18n").get("network.relay.sign_in_rejected"))
			helpers.assert_eq(finished, false)
			helpers.assert_eq(Download.is_active(), false)
			shown().on_retry()
			helpers.assert_eq(#transport.starts, 0, "a retry reads the same receipt")
			helpers.assert_eq(window.completions[2][3], window.completions[1][3])
			State.note_repair({ ok = true, origin = "http://127.0.0.1:11434" })
			shown().on_retry()
			helpers.assert_eq(#transport.starts, 1, "a daemon under its proxy pulls")
		end, debug.traceback)
		State._reset()
		restore()
		if not ok then error(err, 0) end
	end)

	-- pac-direct-fallback-pull: the managed daemon went direct because its PAC
	-- route was unusable; a pull it then could not fetch names both causes.
	local REGISTRY_TIMEOUT = "pull model manifest: Get \"https://registry.ollama.ai/v2/library/qwen/manifests/2b\": "
		.. "dial tcp 104.21.75.227:443: i/o timeout"
	for _, case in ipairs({
		{ name = "a direct fetch after an unusable PAC names both causes", remote = REGISTRY_TIMEOUT,
			stage = "native_proxy_lookup", key = "network.failure.pac_unreachable_direct_failed", logged = 1 },
		{ name = "a registry answer proves the route and keeps the plain failure",
			remote = "pull model manifest: file does not exist", stage = "native_proxy_lookup",
			key = "menu.llm.download_failed", logged = 0 },
		{ name = "a daemon whose routes were looked up keeps the plain failure", remote = REGISTRY_TIMEOUT,
			stage = nil, key = "menu.llm.download_failed", logged = 0 },
		{ name = "another origin than the daemon's keeps the plain failure", remote = REGISTRY_TIMEOUT,
			stage = "native_proxy_lookup", origin = "http://127.0.0.1:11500", key = "menu.llm.download_failed", logged = 0 },
		{ name = "a local transport failure is not a direct fetch", remote = nil, stage = "native_proxy_lookup",
			key = "menu.llm.download_failed", logged = 0 },
	}) do
		helpers.it("(pac-direct-fallback-pull) " .. case.name, function()
			local State = require("ai.engine.ollama.install_state")
			local saved_logger = package.loaded["core.logger.engine.shim"]
			local errors = {}
			package.loaded["core.logger.engine.shim"] = setmetatable({ error = function(_, message, ...)
				errors[#errors + 1] = string.format(message, ...)
			end }, { __index = function() return function() end end })
			local ok, err = xpcall(function()
				State._reset()
				State.note_repair({ ok = true, origin = case.origin or "http://127.0.0.1:11434",
					direct_fallback = case.stage })
				local Download, transport, window = load_fixture()
				helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen"))
				if case.remote then
					transport.starts[1].on_chunk(require("core.text.engine.json").encode({ error = case.remote }) .. "\n")
				end
				transport.starts[1].on_done({ ok = case.remote ~= nil })
				helpers.assert_eq(window.completions[1][2], false)
				helpers.assert_eq(window.completions[1][3], require("core.i18n.engine.i18n").get(case.key))
				local named = 0
				for _, line in ipairs(errors) do
					if line:find(case.stage or "\0", 1, true) and line:find("direct connection failed", 1, true) then
						named = named + 1
					end
				end
				helpers.assert_eq(named, case.logged, "the log names the lookup stage and the direct failure")
			end, debug.traceback)
			package.loaded["core.logger.engine.shim"] = saved_logger
			require("ai.engine.ollama.install_state")._reset()
			restore()
			if not ok then error(err, 0) end
		end)
	end
end)

-- OLL-01 (2026-11-20 managed Ollama campaign): Windows and macOS pull a
-- digest-mismatched model once more, since Ollama has already removed the bad
-- layer, then name the mismatch; Linux failed at once with a generic message.
helpers.describe("Ollama model download: shared pull error classes (OLL-01)", function()
	local Json = require("core.text.engine.json")
	local CORPUS = helpers.driver_root() .. "/../_shared/tests/corpus/llm/ollama_pull_error_vectors.json"

	local function error_frame(message)
		return Json.encode({ error = message }) .. "\n"
	end

	helpers.it("ollama-pull-error-vectors: classes every shared vector as Windows does", function()
		local Download = load_fixture()
		local ok, err = xpcall(function()
			local handle = assert(io.open(CORPUS, "rb"))
			local corpus = Json.decode(handle:read("*a"))
			handle:close()
			helpers.assert_true(#corpus.cases > 0, "the corpus names its cases")
			for _, case in ipairs(corpus.cases) do
				helpers.assert_eq(Download.error_class(case.message), case.class, case.id)
			end
			helpers.assert_eq(Download.error_class(""), nil, "no message names no class")
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("ollama-digest-mismatch: a digest mismatch is pulled once more in the same window", function()
		local Download, transport, window = load_fixture()
		local done = nil
		local ok, err = xpcall(function()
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
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("ollama-digest-mismatch: a second digest mismatch names itself", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			for index = 1, 2 do
				transport.starts[index].on_chunk(error_frame("digest mismatch, file must be downloaded again"))
				transport.starts[index].on_done({ ok = true })
			end
			helpers.assert_eq(#transport.starts, 2, "one retry only")
			helpers.assert_eq(window.completions[1][2], false)
			helpers.assert_eq(window.completions[1][3],
				string.format(require("core.i18n.engine.i18n").get("ollama.digest_mismatch"), "qwen:2b"))
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("ollama-digest-mismatch: another pull error is not retried", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk(error_frame("write: no space left on device"))
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(#transport.starts, 1, "only a digest mismatch removed the layer it would download again")
			helpers.assert_eq(window.completions[1][2], false)
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	-- OLL-14: a pull that filled the disk showed the generic « Download failed ».
	helpers.it("ollama-pull-disk-full: a pull that fills the disk names the full disk", function()
		local I18n = require("core.i18n.engine.i18n")
		for _, text in ipairs({ "write /models/blobs/sha256-a-partial: no space left on device",
			"write C:\\models\\blobs\\sha256-a-partial: There is not enough space on the disk." }) do
			local Download, transport, window = load_fixture()
			local ok, err = xpcall(function()
				helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
				transport.starts[1].on_chunk(error_frame(text))
				transport.starts[1].on_done({ ok = true })
				helpers.assert_eq(window.completions[1][2], false)
				helpers.assert_eq(window.completions[1][3], string.format(I18n.get("ollama.pull_error.disk_full"), "qwen:2b"), text)
				helpers.assert_true(window.completions[1][3] ~= I18n.get("menu.llm.download_failed"), "not the generic failure")
			end, debug.traceback)
			restore()
			if not ok then error(err, 0) end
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
			replace("core.logger.engine.shim", setmetatable({
				info = function(_, template, ...) seen.info[#seen.info + 1] = string.format(template, ...) end,
				error = function(_, template, ...) seen.error[#seen.error + 1] = string.format(template, ...) end,
			}, { __index = real_logger }))
			local Download, transport, window = load_fixture()
			local ok, err = xpcall(function()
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
			end, debug.traceback)
			restore()
			if not ok then error(err, 0) end
		end)
	end

	helpers.it("ollama-pull-disk-full: another pull error keeps the generic failure", function()
		local Download, transport, window = load_fixture()
		local ok, err = xpcall(function()
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			transport.starts[1].on_chunk(error_frame("pull model manifest: read: connection reset by peer"))
			transport.starts[1].on_done({ ok = true })
			helpers.assert_eq(window.completions[1][3], require("core.i18n.engine.i18n").get("menu.llm.download_failed"))
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)

	-- OLL-02: the ceiling is the shared registry's, which Windows reads too.
	helpers.it("ollama-model-pull-ceiling: the pull ceiling comes from the timing registry", function()
		local Download, transport = load_fixture()
		local ok, err = xpcall(function()
			local Timings = require("core.timing.engine.timings")
			helpers.assert_true(Download.start("http://127.0.0.1:11434", "qwen:2b", "Qwen 2B"))
			helpers.assert_eq(transport.starts[1].opts.timeout_ms, Timings.ms("llm", "ollama_model_pull_timeout_ms"))
			helpers.assert_true(Timings.ms("llm", "ollama_model_pull_timeout_ms")
				> Timings.ms("llm", "dependency_bootstrap_timeout_ms"), "a pull may outlast the install budget")
		end, debug.traceback)
		restore()
		if not ok then error(err, 0) end
	end)
end)
