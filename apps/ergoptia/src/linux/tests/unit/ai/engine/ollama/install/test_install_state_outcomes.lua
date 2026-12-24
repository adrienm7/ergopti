--- tests/unit/ai/engine/ollama/install/test_install_state_outcomes.lua

--- ==============================================================================
--- MODULE: Ollama Install State Outcomes
--- DESCRIPTION:
--- Drives the recorded repair result and the page's install state through each
--- cause: what the selector greys, which locale key it shows, which origin a
--- relay refusal or a direct route belongs to, and what the log names.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.ollama.install_state"
local REASON = "model_browser.reason_ollama_missing"
local HERE, ELSEWHERE = "http://127.0.0.1:11434", "http://192.0.2.7:11434"

local function pack(...) return { n = select("#", ...), ... } end

--- Runs a body over a private copy whose dependencies are replaced.
--- @param doubles table Module name to double.
--- @param body function Receives (State, lines).
local function with_state(doubles, body)
	local lines, logger, names = {}, {}, { "core.logger.engine.shim" }
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(tag, template, ...)
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(template, ...)
		end
	end
	for name in pairs(doubles) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	package.loaded["core.logger.engine.shim"] = logger
	for name, double in pairs(doubles) do package.loaded[name] = double end
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), lines) end)
	restore()
	if not ok then error(err, 0) end
end

--- Ports whose managed status and loopback answers are given.
local function ports(overrides)
	overrides = overrides or {}
	return {
		failure = function() return overrides.failure end,
		managed = function() return overrides.managed or "missing" end,
		loopback = function(origin) return origin == HERE end,
	}
end

--- A prediction engine with the given inventory and origin.
local function engine(models, origin)
	return { get_cached_models = function() return models end, get_base_url = function() return origin end }
end

helpers.describe("Ollama install state outcomes", function()
	helpers.it("(install-state-outcomes) names each cause with its availability and reason", function()
		with_state({}, function(State)
			for label, case in pairs({
				["a failed repair wins over models"] = { engine({ "qwen" }, HERE), { failure = "x", managed = "installed" }, "install_failed" },
				["listed models answer"] = { engine({ "qwen" }, HERE), {}, "answering" },
				["another computer's Ollama"] = { engine({}, ELSEWHERE), {}, "remote" },
				["the managed runtime"] = { engine({}, HERE), { managed = "installed" }, "installed" },
				["nothing on this computer"] = { engine({}, HERE), {}, "absent" },
				["an unavailable runtime"] = { engine({}, HERE), { managed = "unavailable" }, "absent" },
				["an empty origin is no other computer"] = { engine({}, ""), {}, "absent" },
				["an origin that is no text"] = { engine({}, 7), {}, "absent" },
				["an inventory that is no table"] = { engine("qwen", HERE), {}, "absent" },
				["no inventory"] = { engine(nil, HERE), {}, "absent" },
				["no engine"] = { nil, {}, "absent" },
				["an engine without readers"] = { {}, { managed = "installed" }, "installed" },
				["readers that are no functions"] = { { get_cached_models = 1, get_base_url = 1 }, {}, "absent" },
			}) do
				local cause = case[3]
				local greyed = cause == "absent" or cause == "install_failed"
				helpers.assert_eq(pack(State.capture(case[1], ports(case[2]))),
					{ n = 3, not greyed, greyed and REASON or nil, cause }, label)
			end
		end)
	end)

	helpers.it("(install-state-outcomes) logs each change of cause once", function()
		with_state({}, function(State, lines)
			State.capture(engine({}, HERE), ports())
			State.capture(engine({}, HERE), ports())
			State.capture(engine({ "qwen" }, HERE), ports())
			local absent = "info " .. MODULE .. " Local Ollama install state: absent."
			helpers.assert_eq(lines, { absent, "info " .. MODULE .. " Local Ollama install state: answering." })
			State._reset()
			State.capture(engine({ "qwen" }, HERE), ports())
			helpers.assert_eq(#lines, 3, "a reset forgets the last cause")
		end)
	end)

	helpers.it("(install-state-outcomes) a failed repair greys the page until one succeeds", function()
		with_state({}, function(State, lines)
			helpers.assert_nil(State.failure())
			State.note_repair({ ok = false, error = "runtime_install_failed" })
			helpers.assert_eq(State.failure(), "runtime_install_failed")
			helpers.assert_eq(select(3, State.capture(engine({ "qwen" }, HERE))), "install_failed",
				"the default ports read the recorded failure")
			State.note_repair({ ok = true })
			helpers.assert_nil(State.failure())
			helpers.assert_eq(select(3, State.capture(engine({ "qwen" }, HERE))), "answering")
			State.note_repair({ ok = true })
			helpers.assert_eq(lines, {
				"warn " .. MODULE .. " Local Ollama repair failed (runtime_install_failed); the page greys Ollama.",
				"info " .. MODULE .. " Local Ollama install state: install_failed.",
				"info " .. MODULE .. " Local Ollama repair succeeded; its failure is cleared.",
				"info " .. MODULE .. " Local Ollama install state: answering.",
			})
		end)
	end)
end)

helpers.describe("Ollama install state outcomes: cancelled results", function()
	helpers.it("(install-state-outcomes) a cancelled or malformed result records nothing", function()
		with_state({}, function(State, lines)
			for _, result in pairs({ { ok = false, error = "runtime_cancelled" }, { error = "x" }, { ok = 1, error = "x" }, 7 }) do
				State.note_repair(result)
				helpers.assert_nil(State.failure())
			end
			State.note_repair(nil)
			State.note_repair({ ok = false, error = "kept" })
			State.note_repair({ ok = 1 })
			State.note_repair({ ok = false, error = "runtime_cancelled" })
			helpers.assert_eq(State.failure(), "kept", "neither clears an earlier failure")
			helpers.assert_eq(#lines, 1)
			State.note_repair({ ok = false })
			helpers.assert_eq(State.failure(), "nil", "a failure without a cause is still a failure")
			State._reset()
			helpers.assert_nil(State.failure())
		end)
	end)

	helpers.it("(install-state-outcomes) a direct route and a relay refusal belong to the daemon's origin", function()
		with_state({}, function(State)
			for reader, field in pairs({ direct_fallback = "direct_fallback", relay_refusal = "relay_refusal" }) do
				local other = field == "relay_refusal" and "direct_fallback" or "relay_refusal"
				State._reset()
				State.note_repair({ ok = true, origin = HERE, [field] = "pac_lookup" })
				helpers.assert_eq(State[reader](HERE), "pac_lookup", field)
				helpers.assert_nil(State[reader](ELSEWHERE), field .. " of another origin")
				helpers.assert_nil(State[reader](nil), field .. " of no origin")
				helpers.assert_nil(State[other](HERE), field .. " is not " .. other)
				State.note_repair({ ok = false, error = "runtime_service_unavailable", origin = HERE })
				helpers.assert_eq(State[reader](HERE), "pac_lookup", "a failed repair leaves the running daemon's " .. field)
				State.note_repair({ ok = true, origin = HERE, [field] = true })
				helpers.assert_nil(State[reader](HERE), field .. " that is no text")
				State.note_repair({ ok = true, origin = HERE, [field] = "pac_lookup" })
				State._reset()
				helpers.assert_nil(State[reader](HERE), "a reset forgets the " .. field)
				State.note_repair({ ok = true, [field] = "pac_lookup" })
				helpers.assert_nil(State[reader](HERE), "a reset forgets the origin of the " .. field)
			end
		end)
	end)

	helpers.it("(install-state-outcomes) without a recorded route no origin is refused or direct", function()
		with_state({}, function(State)
			local function clear(label)
				for _, reader in ipairs({ "direct_fallback", "relay_refusal", "pull_refusal_key" }) do
					helpers.assert_eq(pack(State[reader](nil)), { n = 1 }, label .. ": " .. reader .. " of no origin")
					helpers.assert_eq(pack(State[reader](HERE)), { n = 1 }, label .. ": " .. reader)
				end
			end
			clear("at start")
			State.note_repair({ ok = true })
			clear("after a repair under its own routes")
			State._reset()
			clear("after a reset")
		end)
	end)

	helpers.it("(install-state-outcomes) a refused pull shows the relay's message, else the generic one", function()
		local asked, relay = {}, nil
		relay = { message_key = function(reason) asked[#asked + 1] = reason; return relay.key end, key = "network.relay.sign_in" }
		local loaded = relay
		with_state({ ["core.network.engine.proxy_auth_relay"] = { load = function() return loaded end } }, function(State)
			helpers.assert_eq(pack(State.pull_refusal_key(HERE)), { n = 1 })
			State.note_repair({ ok = true, origin = HERE, relay_refusal = "relay_missing" })
			helpers.assert_nil(State.pull_refusal_key(ELSEWHERE))
			helpers.assert_eq(asked, {}, "a pull that may go ahead asks for no message")
			helpers.assert_eq(State.pull_refusal_key(HERE), "network.relay.sign_in")
			helpers.assert_eq(asked, { "relay_missing" })
			relay.key = nil
			helpers.assert_eq(State.pull_refusal_key(HERE), "network.relay.failed", "a reason without its own message")
			loaded = nil
			helpers.assert_eq(State.pull_refusal_key(HERE), "network.relay.failed", "no relay to ask")
		end)
	end)
end)

helpers.describe("Ollama install state outcomes: managed status", function()
	helpers.it("(install-state-outcomes) the managed status comes from a fresh resolver and its capture", function()
		local resolver, verdict, given = {}, { status = "installed" }, nil
		local build = function() return resolver end
		local read = function(value) given = value; return verdict end
		with_state({ ["ai.engine.ollama.install_resolver"] = { new = function() return build() end },
			["ai.engine.ollama.installed_runtime"] = { capture = function(...) return read(...) end } }, function(State)
			helpers.assert_eq(State.managed_installed(), true)
			helpers.assert_true(given == resolver, "the capture reads the resolver just built")
			helpers.assert_eq(select(3, State.capture(engine({}, HERE))), "installed")
			helpers.assert_eq(select(3, State.capture(engine({}, ELSEWHERE))), "remote", "the real loopback rule")
			for _, value in pairs({ { status = "missing" }, { status = "unavailable" }, { status = 1 }, 7 }) do
				verdict = value
				helpers.assert_eq(State.managed_installed(), false)
			end
			read = function() error({ status = "installed" }) end
			helpers.assert_eq(State.managed_installed(), false, "a raised status is not a status")
			read = function() given = "captured"; return { status = "installed" } end
			given = nil
			for _, broken in ipairs({ function() return nil, "user_home_unavailable" end, function() error({}) end }) do
				build = broken
				helpers.assert_eq(State.managed_installed(), false)
				helpers.assert_nil(given, "nothing is captured without a resolver")
			end
		end)
	end)

	helpers.it("(install-state-outcomes) only the installed status counts as installed", function()
		with_state({}, function(State)
			helpers.assert_eq(State.managed_installed(function() return "installed" end), true)
			helpers.assert_eq(State.managed_installed(function() return "unavailable" end), false)
		end)
	end)
end)
