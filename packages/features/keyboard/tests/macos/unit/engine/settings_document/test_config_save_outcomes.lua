--- tests/unit/keyboard/engine/settings_document/test_config_save_outcomes.lua

--- ==============================================================================
--- MODULE: What A Save Of The Remap Settings Publishes
--- DESCRIPTION:
--- A save writes only what differs from the neutral state, config.toml first,
--- and answers a receipt of the exact bytes it replaced. A publication the disk
--- refuses is said, with the cleanup the caller still owes.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.settings_document.settings_world")

local META, TAP_HOLD, CONFIG = World.META, World.TAP_HOLD, World.CONFIG
local SAVED = "debug karabiner User config saved."
local WRITER = "core.text.engine.toml_codec.writer"

--- A neutral state that says nothing about Karabiner.
local function state_of(world, changes)
	local state = world.config.build_default_state(World.KEYS, World.COMBOS)
	state.enabled = nil
	for field, value in pairs(changes or {}) do state[field] = value end
	return state
end

--- The fields of a receipt its reader restores from; it may carry others.
local function read_back(receipt)
	if receipt == nil then return nil end
	return { path = receipt.path, source = receipt.source, candidate = receipt.candidate,
		verify_absence = receipt.verify_absence, publication_cleanup = receipt.publication_cleanup }
end

--- The bytes of both files after a save of these changes that must pass.
local function saved(tap_hold, config, changes, ...)
	local files
	local args = table.pack(...)
	World.with(tap_hold, config, function(world)
		helpers.assert_eq((World.save(world, state_of(world, changes), table.unpack(args, 1, args.n))), true)
		helpers.assert_eq(World.said(world, "error"), {})
		files = { world.files[TAP_HOLD], world.files[CONFIG] }
	end)
	return files
end

local function written_cases()
	for name, case in pairs({
		["the delay"] = { { tap_hold_timeout_ms = 300 }, tap = "\n[tap_hold]\ntime_activation_seconds = 0.3\n" },
		["the Karabiner switch"] = { { enabled = false }, tap = "\n[karabiner]\nintegration_enabled = false\n" },
		["the Karabiner switch, on too"] = { { enabled = true }, tap = "\n[karabiner]\nintegration_enabled = true\n" },
		["the close consent, once changed"] = { { close_other_instances = false },
			tap = "\n[karabiner]\nclose_other_instances = false\n" },
		["no unchanged close consent"] = { { close_other_instances = true } },
		["a key"] = { { tap_hold_config = { escape = { tap = "copy", hold = "none", timeout_ms = 250 } } },
			tap = "\n[tap_hold.keys.escape]\ntap_action = \"copy\"\ntime_activation_seconds = 0.25\n" },
		["the Tap-Holds switch"] = { { tap_holds_enabled = true }, config = "\n[tap_holds]\nenabled = true\n" },
		["no time limit"] = { { sticky_timeout_ms = 0 }, config = "\n[tap_holds]\nsticky_timeout_ms = 0\n" },
		["the strict tap-hold"] = { { lone_modifier_tap_max_ms = 0 }, config = "\n[tap_holds]\nlone_modifier_tap_max_ms = 0\n" },
		["the combinations master"] = { { key_combinations_enabled = true }, config = "\n[category_enabled]\nkey_combinations = true\n" },
		["the chord switch"] = { { mod_combos_enabled = true }, config = "\n[mod_combos]\nenabled = true\n" },
		["the chord window"] = { { simultaneous_threshold_ms = 60 }, config = "\n[mod_combos]\nsimultaneous_threshold_ms = 60\n" },
		["the symmetry"] = { { combo_symmetric = true }, config = "\n[mod_combos]\nsymmetric = true\n" },
		["a combination"] = { { mod_combos_config = { esc_tab = { tap = "copy", hold = "ctrl", combo = "none" } } },
			config = "\n[mod_combos.config.escape_then_tab]\nhold = \"ctrl\"\ntap = \"copy\"\n" },
		["nothing"] = { {} },
	}) do
		helpers.it("writes " .. name .. " and nothing else", function()
			helpers.assert_eq(saved(META, nil, case[1]), { META .. (case.tap or ""), case.config })
		end)
	end
end

local function kept_cases()
	helpers.it("removes what went back to neutral, and the tables it empties", function()
		local files = saved(META .. "[tap_hold]\ntime_activation_seconds = 0.3\n[tap_hold.keys.escape]\ntap_action = \"copy\"\n"
			.. "hold_modifier = \"shift\"\n",
			"[tap_holds]\nenabled = true\n[category_enabled]\nkey_combinations = true\n[mod_combos]\nsymmetric = true\n"
			.. "[mod_combos.config.escape_then_tab]\ntap = \"copy\"\n", {})
		helpers.assert_eq({ files[1]:find("0.3", 1, true), files[1]:find("copy", 1, true), files[1]:find("hold_modifier", 1, true) }, {})
		for _, key in ipairs({ "enabled = ", "key_combinations", "symmetric", "copy" }) do
			helpers.assert_nil(files[2]:find(key, 1, true), key)
		end
	end)

	helpers.it("keeps what it does not own of a binding, also when the user edits it", function()
		local head = META .. "[tap_hold.keys.escape]\nfuture = 1\ntap_action = "
		helpers.assert_eq(saved(head .. "\"copy\"\n", nil, { tap_hold_config = { escape = { tap = "paste", hold = "none" } } }, nil, nil,
			{ leaves = { ["tap_holds.config.escape"] = true } })[1], head .. "\"paste\"\n")
	end)

	helpers.it("changes a chord window near the longest", function()
		helpers.assert_eq(saved(META, "[mod_combos]\nsimultaneous_threshold_ms = 900\n", { simultaneous_threshold_ms = 60 })[2],
			"[mod_combos]\nsimultaneous_threshold_ms = 60\n")
	end)
end

local function candidate_cases()
	helpers.it("passes over a key or combination it cannot place while nothing is bound to it", function()
		local nothing = { tap = "none", hold = "none", combo = "none" }
		helpers.assert_eq(saved(META, nil, { tap_hold_config = { retired_key = { tap = "none", hold = "none" } },
			mod_combos_config = { retired_pair = nothing } }), { META })
	end)

	helpers.it("leaves alone a master switch section read as no table", function()
		World.with(META, nil, function(world)
			local read = world.config._read_config_part
			world.config._read_config_part = function(path)
				local _, source = read(path)
				return { category_enabled = "on" }, source, nil
			end
			local ok = World.save(world, state_of(world))
			world.config._read_config_part = read
			helpers.assert_eq({ ok, World.said(world, "error") }, { true, {} })
		end)
	end)

	helpers.it("leaves a global delay of 0.3005 s as written until the user changes it (global-delay-fraction)", function()
		local head = META .. "[tap_hold]\ntime_activation_seconds = "
		World.with(head .. "0.3005 # mine\n", nil, function(world)
			local state = World.load(world)
			state.enabled, state.close_other_instances = nil, nil
			state.tap_hold_config.escape.tap = "copy"
			helpers.assert_eq((World.save(world, state)), true)
			helpers.assert_eq(world.files[TAP_HOLD], head .. "0.3005 # mine\n\n[tap_hold.keys.escape]\ntap_action = \"copy\"\n")
			state.tap_hold_timeout_ms = 250
			helpers.assert_eq((World.save(world, state)), true)
			helpers.assert_contains(world.files[TAP_HOLD], "time_activation_seconds = 0.25")
		end)
	end)

	helpers.it("changes a one-shot timeout and a lone-tap window already set", function()
		helpers.assert_eq(saved(META, "[tap_holds]\nlone_modifier_tap_max_ms = 300\nsticky_timeout_ms = 7\n",
			{ sticky_timeout_ms = 9, lone_modifier_tap_max_ms = 400 })[2],
			"[tap_holds]\nlone_modifier_tap_max_ms = 400\nsticky_timeout_ms = 9\n")
	end)

	helpers.it("hands on a key's delay as the candidate gives it, for the next load to name", function()
		World.with(META, nil, function(world)
			helpers.assert_eq((World.save(world, state_of(world, { tap_hold_config = { escape = { timeout_ms = "none" } } }))), true)
			World.said(world)
			World.load(world)
			helpers.assert_eq(World.said(world, "warn"), { World.outdated("tap_hold.keys.escape.time_activation_seconds", TAP_HOLD,
				"a key's delay is refused (wrong_type, 0.001..10 s); the key follows the global delay") })
		end)
	end)

	helpers.it("keeps the close consent in step once the file holds it", function()
		local head = META .. "[karabiner]\nclose_other_instances = "
		helpers.assert_eq(saved(head .. "false\n", nil, { close_other_instances = true })[1], head .. "true\n")
		helpers.assert_eq(saved(head .. "false\n", nil, {})[1], head .. "false\n")
	end)

	helpers.it("keeps what it does not own of both files, comments included", function()
		local tap = "# mine\n" .. META .. "[future]\na = 1 # kept\n"
		local config = "# mine too\n[mod_combos]\nother = [1]\n[category_enabled]\ngestures = false\n"
		local files = saved(tap, config, { mod_combos_enabled = false, key_combinations_enabled = false })
		helpers.assert_eq(files[1], tap)
		for _, line in ipairs({ "# mine too\n", "other = [1]\n", "gestures = false\n", "enabled = false\n", "key_combinations = false\n" }) do
			helpers.assert_contains(files[2], line)
		end
	end)

	helpers.it("says the retired switch is ignored when it saves beside it", function()
		World.with(META .. "[karabiner]\nenabled = false\n", nil, function(world)
			helpers.assert_eq((World.save(world, state_of(world))), true)
			helpers.assert_eq(World.said(world), { World.outdated("karabiner.enabled", TAP_HOLD,
				"the retired integration key is ignored; integration_enabled owns consent"), SAVED })
		end)
	end)
end

local function editor_cases()
	helpers.it("hands an editor the document, of the file or of none", function()
		local function add(document) document.keyboards = { built_in = { chords = { ctrl_KeyA = "copy" } } } end
		local chord = "\n[keyboards.built_in.chords]\nctrl_KeyA = \"copy\"\n"
		helpers.assert_eq(saved(META, nil, { edit_document = add })[1], META .. chord)
		World.with(nil, nil, function(world)
			helpers.assert_eq((World.save(world, state_of(world, { edit_document = add }))), true)
			helpers.assert_eq(require("core.text.engine.toml.codec").decode(world.files[TAP_HOLD]),
				{ _meta = { schema_version = 1 }, keyboards = { built_in = { chords = { ctrl_KeyA = "copy" } } } })
		end)
	end)

	helpers.it("hands the model the edited section, not the one it read", function()
		World.with(META .. "[keyboards.built_in.chords]\nctrl_KeyA = \"copy\"\n", nil, function(world)
			local File = require("tap_hold.engine.file")
			local encode, seen = File.encode, nil
			File.encode = function(file, model) seen = model.keyboards return encode(file, model) end
			local new = { built_in = { chords = { ctrl_KeyA = "paste" } } }
			local ok = World.save(world, state_of(world, { edit_document = function(document) document.keyboards = new end }))
			File.encode = encode
			helpers.assert_eq({ ok, seen }, { true, new })
			helpers.assert_contains(world.files[TAP_HOLD], 'ctrl_KeyA = "paste"')
		end)
	end)
end

local function reset_cases()
	helpers.it("a reset writes every owned setting and keeps another driver's", function()
		World.with(META .. "[tap_hold.keys.escape]\ntap_action = \"copy\"\n[future]\na = 1\n",
			"[tap_holds]\nsticky_timeout_ms = 7\n[mod_combos]\nenabled = false\n[mod_combos.config.tab_then_escape]\ntap = \"copy\"\n"
			.. "[other]\nb = 2\n", function(world)
			local state = world.config.build_default_state(World.KEYS, World.COMBOS)
			helpers.assert_eq((World.save(world, state, true)), true)
			local decode = require("core.text.engine.toml.codec").decode
			local tap, config = decode(world.files[TAP_HOLD]), decode(world.files[CONFIG])
			helpers.assert_eq(tap, { _meta = { schema_version = 1 }, future = { a = 1 },
				karabiner = { integration_enabled = true }, tap_hold = { time_activation_seconds = 0.2 } })
			helpers.assert_eq(config, { other = { b = 2 },
				tap_holds = { enabled = false, sticky_timeout_ms = 2000, lone_modifier_tap_max_ms = 500 },
				-- A pair of this build is emptied, its header line left.
				mod_combos = { simultaneous_threshold_ms = 100, symmetric = false, config = { tab_then_escape = {} } } })
		end)
	end)

	helpers.it("a reset starts a new file over bytes that do not parse, or none", function()
		for _, bytes in ipairs({ "= =", false }) do
			World.with(bytes or nil, nil, function(world)
				local ok, detail, receipt = World.save(world, state_of(world), true)
				helpers.assert_eq({ ok, detail }, { true, nil })
				helpers.assert_eq(receipt.source, bytes and { status = "ok", content = bytes } or { status = "absent" })
				helpers.assert_eq(require("core.text.engine.toml.codec").decode(world.files[TAP_HOLD]),
					{ _meta = { schema_version = 1 }, tap_hold = { time_activation_seconds = 0.2 } })
			end)
		end
	end)

	helpers.it("a reset writes the same new file over none as over bytes that do not parse", function()
		local written = {}
		for index, bytes in ipairs({ "= =", false }) do
			local changes = { tap_hold_config = { escape = { tap = "copy", timeout_ms = 0 } }, tap_hold_timeout_ms = 1234.5 }
			written[index] = saved(bytes or nil, nil, changes, true)[1]
		end
		helpers.assert_contains(written[1], "time_activation_seconds = 0\n")
		helpers.assert_eq(written[2], written[1])
	end)

	helpers.it("rewrites a file that does not parse once its bytes are backed up, and says so", function()
		World.with("= =", nil, function(world)
			helpers.assert_eq((World.save(world, state_of(world, { tap_hold_timeout_ms = 300 }), nil,
				{ status = "ok", content = "= =" })), true)
			helpers.assert_eq(World.said(world), { "warn karabiner Rewriting the unparseable user config at '" .. TAP_HOLD
				.. "'; its exact bytes are in the scope backup.", SAVED })
			helpers.assert_eq(World.load(world).tap_hold_timeout_ms, 300)
		end)
	end)
end

local function receipt_cases()
	helpers.it("answers what it replaced in both files", function()
		World.with(META, nil, function(world)
			local ok, detail, receipt = World.save(world, state_of(world, { tap_holds_enabled = true, tap_hold_timeout_ms = 300 }))
			helpers.assert_eq({ ok, detail }, { true, nil })
			helpers.assert_eq(read_back(receipt), { path = TAP_HOLD, source = { status = "ok", content = META },
				candidate = world.files[TAP_HOLD], verify_absence = true })
			helpers.assert_eq(read_back(receipt.companion), { path = CONFIG, source = { status = "absent" },
				candidate = world.files[CONFIG], verify_absence = true })
			helpers.assert_nil(receipt.publication_cleanup)
			helpers.assert_nil(receipt.companion.publication_cleanup)
			helpers.assert_eq({ world.writes[1].path, world.writes[2].path }, { CONFIG, TAP_HOLD })
			helpers.assert_eq(World.said(world), { SAVED })
		end)
	end)

	local refusal = "error karabiner Cannot atomically publish user config to '" .. TAP_HOLD .. "' — settings NOT saved."

	helpers.it("answers why tap_hold.toml was not published, and the cleanup it owes", function()
		World.with(META, nil, function(world)
			local function cleanup() end
			local state = state_of(world, { tap_hold_timeout_ms = 300 })
			world.refused[TAP_HOLD] = function() return false, "busy" end
			helpers.assert_eq({ World.save(world, state) }, { false, "busy" })
			world.refused[TAP_HOLD] = function() error("disk gone", 0) end
			local raised, reason = World.save(world, state)
			helpers.assert_eq({ raised, reason }, { false, "disk gone" })
			world.refused[TAP_HOLD] = function() return nil, "busy", "not a cleanup" end
			helpers.assert_eq({ World.save(world, state) }, { false, "busy" })
			world.refused[TAP_HOLD] = function() return false, "half done", cleanup end
			local ok, detail, receipt = World.save(world, state)
			helpers.assert_eq({ ok, detail }, { false, "half done" })
			helpers.assert_true(receipt.publication_cleanup == cleanup and receipt.companion == nil)
			helpers.assert_eq(World.said(world), { refusal, refusal, refusal, refusal })
			helpers.assert_eq(world.files[TAP_HOLD], META)
			world.refused[TAP_HOLD] = function() return true, nil, cleanup end
			ok, detail, receipt = World.save(world, state)
			helpers.assert_eq({ ok, detail }, { true, nil })
			helpers.assert_true(receipt.publication_cleanup == cleanup)
			world.refused[TAP_HOLD] = function() return true, nil, "not a cleanup" end
			receipt = select(3, World.save(world, state))
			helpers.assert_nil(receipt.publication_cleanup)
		end)
	end)

	helpers.it("answers the published config.toml when tap_hold.toml is refused after it", function()
		World.with(META, nil, function(world)
			world.refused[TAP_HOLD] = function() return false, "busy" end
			local ok, detail, receipt = World.save(world, state_of(world, { tap_holds_enabled = true }))
			helpers.assert_eq({ ok, detail, receipt.companion.candidate }, { false, "busy", "\n[tap_holds]\nenabled = true\n" })
			helpers.assert_nil(receipt.publication_cleanup)
		end)
	end)
end

--- Saves a config.toml row through a writer that answers as told.
--- @param prepare function Stands for prepare_batch.
--- @param publish function|nil Stands for publish_if_unchanged.
--- @param check function Receives what the save answered and the world.
local function through_writer(prepare, publish, check)
	World.with(META, "[mod_combos]\n", function(world)
		local kept = package.loaded[WRITER]
		package.loaded[WRITER] = { prepare_batch = prepare, publish_if_unchanged = publish }
		local answer = table.pack(pcall(World.save, world, state_of(world, { tap_holds_enabled = true })))
		package.loaded[WRITER] = kept
		helpers.assert_true(answer[1], tostring(answer[2]))
		check({ answer[2], answer[3] }, answer[4], world)
	end)
end

local function companion_cases()
	helpers.it("stops before both files when the rows of config.toml cannot be prepared", function()
		for _, answer in ipairs({ { false, "twin" }, { true, "twin", nil }, { nil, "twin", "text" } }) do
			through_writer(function() return answer[1], answer[2], answer[3] end, function() error("published") end,
				function(outcome, receipt, world)
					helpers.assert_eq({ outcome, receipt, world.writes }, { { false }, nil, {} })
					helpers.assert_eq(World.said(world), { "error karabiner The tap-hold rows of '" .. CONFIG
						.. "' cannot be prepared (twin) — settings NOT saved." })
				end)
		end
	end)

	helpers.it("answers why config.toml was not published, and never goes on to tap_hold.toml", function()
		local function cleanup() end
		local function prepare() return true, nil, "candidate" end
		for _, case in ipairs({
			{ function() return false, "busy" end, "busy" },
			{ function() return nil, "busy", "not a cleanup" end, "busy" },
			{ function() error("disk gone", 0) end, "disk gone" },
			{ function() return false, "half done", cleanup end, "half done", true },
		}) do
			through_writer(prepare, case[1], function(outcome, receipt, world)
				helpers.assert_eq(outcome, { false, case[2] })
				-- What a refusal without a cleanup hands back is its reader's to state.
				if case[3] then
					helpers.assert_eq(read_back(receipt), { path = CONFIG, candidate = "candidate", verify_absence = true,
						source = { status = "ok", content = "[mod_combos]\n" }, publication_cleanup = cleanup })
				end
				helpers.assert_eq(world.writes, {})
				helpers.assert_eq(World.said(world),
					{ "error karabiner Cannot publish the tap-hold rows to '" .. CONFIG .. "' — settings NOT saved." })
			end)
		end
	end)

	helpers.it("publishes over the source the writer prepared on, or over the one the save read", function()
		local witnessed = { status = "ok", content = "witnessed" }
		for _, source in ipairs({ witnessed, false }) do
			local published
			through_writer(function() return true, nil, "candidate", source or nil end,
				function(path, content, files, expected)
					published = { path, content, files == require("core.fs.adapters.file_system"), expected }
					return true, nil, "not a cleanup"
				end, function(outcome, receipt)
					helpers.assert_eq(outcome, { true })
					helpers.assert_nil(receipt.companion.publication_cleanup)
					helpers.assert_eq(published, { CONFIG, "candidate", true, source or { status = "ok", content = "[mod_combos]\n" } })
				end)
		end
	end)
end

local function adoption_cases()
	helpers.it("hands the published config.toml to the preferences that loaded it", function()
		local name = "settings.engine.preferences.preferences"
		for _, case in ipairs({ { loaded = true, adopts = true }, { loaded = true, adopts = false }, { loaded = false } }) do
			World.with(META, "[mod_combos]\n", function(world)
				local kept, handed = package.loaded[name], {}
				package.loaded[name] = {
					source_snapshot = function(path) if case.loaded then return { path = path } end end,
					replace_source = function(...) handed[#handed + 1] = { ... } return case.adopts end,
				}
				local ok, done = pcall(World.save, world, state_of(world, { tap_holds_enabled = true }))
				package.loaded[name] = kept
				helpers.assert_eq({ ok, done }, { true, true })
				helpers.assert_eq(handed, case.loaded and { { CONFIG, { status = "ok", content = "[mod_combos]\n" },
					{ status = "ok", content = world.files[CONFIG] } } } or {})
				local said = { SAVED }
				if case.adopts == false then
					table.insert(said, 1, "warn karabiner The preferences did not adopt the tap-hold rows written to '" .. CONFIG .. "'.")
				end
				helpers.assert_eq(World.said(world), said)
			end)
		end
	end)
end

helpers.describe("Remap settings save: what is written (config-save-outcomes)", written_cases)
helpers.describe("Remap settings save: what is kept or removed (config-save-outcomes)", kept_cases)
helpers.describe("Remap settings save: what the candidate holds (config-save-outcomes)", candidate_cases)
helpers.describe("Remap settings save: the keyboards editor (config-save-outcomes)", editor_cases)
helpers.describe("Remap settings save: resets (config-save-outcomes)", reset_cases)
helpers.describe("Remap settings save: receipts (config-save-outcomes)", receipt_cases)
helpers.describe("Remap settings save: config.toml first (config-save-outcomes)", companion_cases)
helpers.describe("Remap settings save: the preferences (config-save-outcomes)", adoption_cases)
