--- common/tests/lua/layouts/composer_contract.lua

--- Exercises a driver's composer operations (packages/layout/editor/docs/layout-composer.md) with the
--- shared composer corpus: what the page may save, the record entry, the
--- stored declaration, the sources sent to the page, the removal, and the
--- messages of the layout manager bridge. An Ergopti layout source saved in
--- place of a composition (the shared source corpus and its compiled
--- .keylayout) goes through the same install. The native installation,
--- transport and input-source ports stay controlled by the driver's manager fixture.
return function(helpers, Json, ports)
	local layouts_dir = helpers.driver_root() .. "/../common/tests/corpus/layouts/"
	local function corpus(name, folder)
		local handle = assert(io.open(layouts_dir .. (folder or "composer") .. "/" .. name, "rb"))
		local text = handle:read("*a")
		handle:close()
		return text
	end
	local KEYLAYOUT = corpus("_generated/composed.keylayout")
	local DECLARATION = corpus("composition.json")
	local SOURCE = corpus("source.toml", "source")
	local SOURCE_KEYLAYOUT = corpus("source.keylayout", "source")
	local FAKE_DIGEST = string.rep("ab", 32)
	local SOURCE_DIGEST = string.rep("cd", 32)
	local DECLARATION_PATH = ports.config_dir .. "layout_composer/composition.json"
	local SOURCE_PATH = ports.config_dir .. "layout_composer/layout_source.toml"
	local EMULATION_PATH = ports.config_dir .. "layout_composer/layout_source_emulation.json"
	-- The table the shared compiler writes for this platform (source_emulation.json).
	local EMULATION_TABLES = Json.decode(corpus("_generated/source_emulation.json", "source"))
	local function emulation_text(platform, change)
		local table_ = Json.decode(Json.encode(EMULATION_TABLES[platform]))
		if change then change(table_) end
		return Json.encode(table_)
	end
	local EMULATION = emulation_text(ports.platform)

	local function replace_once(text, old, new)
		local first, last = text:find(old, 1, true)
		assert(first, "target not found: " .. old)
		return text:sub(1, first - 1) .. new .. text:sub(last + 1)
	end

	--- A fresh manager whose digest answers for the corpus layout.
	local function fresh(options)
		local registry, deps, state = ports.manager(options or { files = ports.files() })
		deps.config_dir = ports.config_dir
		local digest = deps.transport.sha256
		deps.transport.sha256 = function(text, callback)
			if text == KEYLAYOUT then callback(FAKE_DIGEST, nil) return end
			if text == SOURCE_KEYLAYOUT then callback(SOURCE_DIGEST, nil) return end
			return digest(text, callback)
		end
		if ports.prepare then ports.prepare(deps, state) end
		return registry, deps, state
	end

	local function saved(registry, deps, payload)
		local result = { calls = 0 }
		registry.composer_save(payload, function(ok, code, detail, used)
			result.calls = result.calls + 1
			result.ok, result.code, result.detail, result.used = ok, code, detail, used
		end, deps)
		helpers.assert_eq(result.calls, 1, "a save settles exactly once")
		return result
	end

	helpers.describe("layout composer (" .. ports.name .. "): saving", function()
		helpers.it("refuses what the compiled layout does not say (layout-composer)", function()
			local registry, deps, state = fresh()
			local refused = {
				["a renamed layout"] = { declaration = DECLARATION, keylayout = replace_once(KEYLAYOUT, "Composer Corpus", "Other") },
				["not a composer product"] = {
					declaration = DECLARATION,
					keylayout = replace_once(KEYLAYOUT, 'mapSet="composed"', 'mapSet="layout"'),
				},
				["a non-text layout"] = { declaration = DECLARATION, keylayout = 5 },
				["bad json"] = { declaration = "{ nope", keylayout = KEYLAYOUT },
				["unknown schema"] = {
					declaration = replace_once(DECLARATION, '"schema_version": 1', '"schema_version": 9'),
					keylayout = KEYLAYOUT,
				},
				["unknown convention"] = {
					declaration = replace_once(DECLARATION, '"iso"', '"jis"'),
					keylayout = KEYLAYOUT,
				},
				["an oversized layout"] = {
					declaration = DECLARATION,
					keylayout = KEYLAYOUT .. string.rep(" ", deps.settings.max_file_bytes),
				},
			}
			for label, payload in pairs(refused) do
				local result = saved(registry, deps, payload)
				helpers.assert_true(not result.ok, label .. " must be refused")
				helpers.assert_eq(result.code, "invalid", label)
			end
			helpers.assert_nil(state.files[DECLARATION_PATH], "nothing is stored")
			helpers.assert_nil(state.files[ports.local_dir .. "installed.json"], "nothing is recorded")
		end)

		helpers.it("stores the declaration and installs a recorded composed layout (layout-composer)", function()
			local registry, deps, state = fresh()
			local result = saved(registry, deps, { declaration = DECLARATION, keylayout = KEYLAYOUT, use = false })
			helpers.assert_true(result.ok, "the save must succeed: " .. tostring(result.detail))
			helpers.assert_eq(result.used, false)
			helpers.assert_eq(state.files[DECLARATION_PATH], DECLARATION, "the declaration is stored as sent")
			helpers.assert_eq(state.files[ports.installed_copy], KEYLAYOUT, "the layout is installed unchanged")
			local entry = Json.decode(state.files[ports.local_dir .. "installed.json"]).layouts.composed
			helpers.assert_eq(entry.sha256, FAKE_DIGEST)
			helpers.assert_eq(entry.size, #KEYLAYOUT)
			helpers.assert_eq(entry.keycode_convention, "iso")
			helpers.assert_eq(entry.name, "Composer Corpus")
			helpers.assert_eq(ports.selections(state), 0, "saving alone selects nothing")

			local used = saved(registry, deps, { declaration = DECLARATION, keylayout = KEYLAYOUT, use = true })
			helpers.assert_true(used.ok, "the second save must succeed: " .. tostring(used.detail))
			helpers.assert_eq(used.used, true)
			helpers.assert_eq(ports.selections(state), 1, "use selects the composed layout")
		end)
	end)

	helpers.describe("layout composer (" .. ports.name .. "): opening and removing", function()
		helpers.it("sends the verified sources and the stored composition (layout-composer)", function()
			local registry, deps = fresh()
			local data
			registry.composer_open(function(payload) data = payload end, deps)
			helpers.assert_true(data ~= nil, "the page gets its data")
			helpers.assert_eq(data.platform, ports.platform)
			helpers.assert_eq(data.shortcuts, ports.shortcuts)
			helpers.assert_eq(data.declaration, nil, "no composition yet")
			local by_id = {}
			for _, source in ipairs(data.sources) do by_id[source.id] = source end
			helpers.assert_true(by_id.ergol ~= nil and by_id.ergopti ~= nil, "the shipped layouts are sources")
			helpers.assert_eq(by_id.composed, nil, "the composition is not its own source")
			helpers.assert_eq(by_id.ergol.convention, "ansi")
			helpers.assert_eq(by_id.ergol.text, ports.registry_text("ergol/ergol.keylayout"))
			saved(registry, deps, { declaration = DECLARATION, keylayout = KEYLAYOUT, use = false })
			registry.composer_open(function(payload) data = payload end, deps)
			helpers.assert_eq(data.declaration, DECLARATION)
			helpers.assert_eq(data.active, false)
		end)

		helpers.it("leaves a layout out of the sources when its checksum is wrong (layout-composer)", function()
			local registry, deps = fresh()
			local digest = deps.transport.sha256
			deps.transport.sha256 = function(text, callback)
				if text == ports.registry_text("ergol/ergol.keylayout") then callback(string.rep("0", 64), nil) return end
				return digest(text, callback)
			end
			local data
			registry.composer_open(function(payload) data = payload end, deps)
			local ids = {}
			for _, source in ipairs(data.sources) do ids[source.id] = true end
			helpers.assert_true(not ids.ergol and ids.ergopti, "only the damaged layout is left out")
		end)

		helpers.it("removes the installed layout and its declaration (layout-composer)", function()
			local registry, deps, state = fresh()
			saved(registry, deps, { declaration = DECLARATION, keylayout = KEYLAYOUT, use = false })
			local result = { calls = 0 }
			registry.composer_remove(function(ok, code, detail)
				result.calls, result.ok, result.code, result.detail = result.calls + 1, ok, code, detail
			end, deps)
			helpers.assert_eq(result.calls, 1)
			helpers.assert_true(result.ok, "the removal must succeed: " .. tostring(result.detail))
			helpers.assert_nil(state.files[DECLARATION_PATH])
			helpers.assert_nil(state.files[ports.installed_copy])
			helpers.assert_eq(Json.decode(state.files[ports.local_dir .. "installed.json"]).layouts.composed, nil)
		end)
	end)

	helpers.describe("layout composer (" .. ports.name .. "): an Ergopti layout source", function()
		helpers.it("refuses a source the compiled layout does not match (layout-source)", function()
			local registry, deps, state = fresh()
			local refused = {
				["not toml"] = { source = "format = ", keylayout = SOURCE_KEYLAYOUT },
				["another format"] = {
					source = replace_once(SOURCE, 'format = "ergopti-layout"', 'format = "kalamine"'),
					keylayout = SOURCE_KEYLAYOUT,
				},
				["a future version"] = {
					source = replace_once(SOURCE, "version = 1", "version = 2"),
					keylayout = SOURCE_KEYLAYOUT,
				},
				["another layout"] = { source = SOURCE, keylayout = KEYLAYOUT },
				["a renamed internal name"] = {
					source = replace_once(SOURCE, 'format = "bundle"', 'format = "bundle"\ninternal_name = "other"'),
					keylayout = SOURCE_KEYLAYOUT,
				},
				["an oversized source"] = {
					source = SOURCE .. string.rep(" ", 262145),
					keylayout = SOURCE_KEYLAYOUT,
				},
				["both forms"] = { source = SOURCE, declaration = DECLARATION, keylayout = SOURCE_KEYLAYOUT },
			}
			for label, payload in pairs(refused) do
				local result = saved(registry, deps, payload)
				helpers.assert_true(not result.ok, label .. " must be refused")
				helpers.assert_eq(result.code, "invalid", label)
			end
			helpers.assert_nil(state.files[SOURCE_PATH], "nothing is stored")
			helpers.assert_nil(state.files[ports.local_dir .. "installed.json"], "nothing is recorded")
		end)

		helpers.it("stores the source, installs its layout and replaces the other form (layout-source)", function()
			local registry, deps, state = fresh()
			local result = saved(registry, deps, { source = SOURCE, keylayout = SOURCE_KEYLAYOUT, use = false })
			helpers.assert_true(result.ok, "the save must succeed: " .. tostring(result.detail))
			helpers.assert_eq(state.files[SOURCE_PATH], SOURCE, "the source is stored as sent")
			helpers.assert_eq(state.files[ports.installed_copy], SOURCE_KEYLAYOUT, "its layout is installed unchanged")
			local entry = Json.decode(state.files[ports.local_dir .. "installed.json"]).layouts.composed
			helpers.assert_eq(entry.sha256, SOURCE_DIGEST)
			helpers.assert_eq(entry.name, "Source Fixture")
			helpers.assert_eq(entry.keyboard_name, "source_fixture")
			helpers.assert_eq(entry.keycode_convention, "iso")
			local data
			registry.composer_open(function(payload) data = payload end, deps)
			helpers.assert_eq(data.source, SOURCE)
			helpers.assert_eq(data.declaration, nil)

			helpers.assert_true(saved(registry, deps, { declaration = DECLARATION, keylayout = KEYLAYOUT }).ok)
			helpers.assert_nil(state.files[SOURCE_PATH], "a composition replaces the source")
			registry.composer_open(function(payload) data = payload end, deps)
			helpers.assert_eq(data.source, nil)
			helpers.assert_eq(data.declaration, DECLARATION)
			helpers.assert_true(saved(registry, deps, { source = SOURCE, keylayout = SOURCE_KEYLAYOUT }).ok)
			helpers.assert_nil(state.files[DECLARATION_PATH], "a source replaces the composition")

			local removed
			registry.composer_remove(function(ok) removed = ok end, deps)
			helpers.assert_true(removed, "the removal must succeed")
			helpers.assert_nil(state.files[SOURCE_PATH], "the removal deletes the source")
			helpers.assert_nil(state.files[ports.installed_copy])
		end)
	end)

	helpers.describe("layout composer (" .. ports.name .. "): a source's emulation table", function()
		helpers.it("refuses an emulation table that is not this source's for this driver (layout-source)", function()
			local registry, deps, state = fresh()
			local other = ports.platform == "linux" and "macos" or "linux"
			local refused = {
				["not json"] = "{",
				["another platform"] = emulation_text(other),
				["another layout"] = emulation_text(ports.platform, function(t) t.layout = "other" end),
				["a future version"] = emulation_text(ports.platform, function(t) t.version = 2 end),
				["an unknown hold layer"] = emulation_text(ports.platform,
					function(t) t.tap_holds[1].hold_layer = "missing" end),
				["an oversized table"] = EMULATION .. string.rep(" ", 262145),
			}
			for label, emulation in pairs(refused) do
				local result = saved(registry, deps, { source = SOURCE, emulation = emulation, keylayout = SOURCE_KEYLAYOUT })
				helpers.assert_true(not result.ok, label .. " must be refused")
				helpers.assert_eq(result.code, "invalid", label)
			end
			local beside = saved(registry, deps, { declaration = DECLARATION, emulation = EMULATION, keylayout = KEYLAYOUT })
			helpers.assert_true(not beside.ok, "an emulation table comes only with a source")
			helpers.assert_nil(state.files[SOURCE_PATH], "nothing is stored")
			helpers.assert_nil(state.files[EMULATION_PATH], "no table is stored")
		end)

		helpers.it("stores the table with its source and drops it with the source (layout-source)", function()
			local registry, deps, state = fresh()
			local result = saved(registry, deps, { source = SOURCE, emulation = EMULATION, keylayout = SOURCE_KEYLAYOUT })
			helpers.assert_true(result.ok, "the save must succeed: " .. tostring(result.detail))
			helpers.assert_eq(state.files[EMULATION_PATH], EMULATION, "the table is stored as sent")
			helpers.assert_true(saved(registry, deps, { source = SOURCE, keylayout = SOURCE_KEYLAYOUT }).ok)
			helpers.assert_nil(state.files[EMULATION_PATH], "a source saved without a table drops the old one")
			helpers.assert_true(saved(registry, deps, { source = SOURCE, emulation = EMULATION,
				keylayout = SOURCE_KEYLAYOUT }).ok)
			helpers.assert_true(saved(registry, deps, { declaration = DECLARATION, keylayout = KEYLAYOUT }).ok)
			helpers.assert_nil(state.files[EMULATION_PATH], "a composition drops the table")
			helpers.assert_true(saved(registry, deps, { source = SOURCE, emulation = EMULATION,
				keylayout = SOURCE_KEYLAYOUT }).ok)
			local removed
			registry.composer_remove(function(ok) removed = ok end, deps)
			helpers.assert_true(removed, "the removal must succeed")
			helpers.assert_nil(state.files[EMULATION_PATH], "the removal deletes the table")
		end)
	end)

	-- The source compiled straight to the XKB writer's canonical form
	-- (layout_composer/target_compiler.js hostTarget): here the fixture's
	-- .keylayout reading with a layer on XKB's fifth level, held by Left Ctrl.
	local TARGET_PATH = ports.config_dir .. "layout_composer/layout_source_xkb.json"
	local function target_text(change)
		local canonical = assert(require("layouts.engine.composer.keylayout").parse(SOURCE_KEYLAYOUT))
		table.insert(canonical.selects, 1, { index = 99, modifiers = { { required = { "level5" }, optional = {} } } })
		for _, set in ipairs(canonical.key_map_sets) do
			if set.id == canonical.map_set then
				set.key_maps[#set.key_maps + 1] = { index = 99, keys = { { code = 0, output = "\206\177" } } }
			end
		end
		local target = { format = "ergopti-layout-target", version = 1, layout = "source_fixture", platform = "linux",
			canonical = canonical, level5 = { keys = { { xkb = "LCTL", keysym = "ISO_Level5_Shift" } } } }
		if change then change(target) end
		return Json.encode(target)
	end

	helpers.describe("layout composer (" .. ports.name .. "): a source's converter target", function()
		helpers.it("refuses a converter target off Linux, beside a composition or not this source's (direct-xkb-install)", function()
			local registry, deps, state = fresh()
			local refused = {
				["not json"] = "{",
				["another layout"] = target_text(function(t) t.layout = "other" end),
				["another platform"] = target_text(function(t) t.platform = "macos" end),
				["a future version"] = target_text(function(t) t.version = 2 end),
				["another layout name"] = target_text(function(t) t.canonical.name = "other" end),
				["an unresolved action"] = target_text(function(t)
					t.canonical.key_map_sets[1].key_maps[1].keys[1] = { code = 0, action = "missing" } end),
				["a fifth level on a bad keysym"] = target_text(function(t) t.level5.keys[1].keysym = "Control_L" end),
			}
			if ports.platform ~= "linux" then refused = { ["any target off Linux"] = target_text() } end
			for label, target in pairs(refused) do
				local result = saved(registry, deps, { source = SOURCE, target = target, keylayout = SOURCE_KEYLAYOUT })
				helpers.assert_true(not result.ok, label .. " must be refused")
				helpers.assert_eq(result.code, "invalid", label)
			end
			local beside = saved(registry, deps, { declaration = DECLARATION, target = target_text(), keylayout = KEYLAYOUT })
			helpers.assert_true(not beside.ok, "a converter target comes only with a source")
			helpers.assert_nil(state.files[TARGET_PATH], "nothing is stored")
		end)

		if ports.platform ~= "linux" then return end

		-- The source's levels no .keylayout holds reach the Linux install (direct XKB compiler, 2026-11-13).
		helpers.it("installs the XKB written from the source's converter target (direct-xkb-install)", function()
			local registry, deps, state = fresh()
			local target = target_text()
			local result = saved(registry, deps, { source = SOURCE, target = target, keylayout = SOURCE_KEYLAYOUT, use = false })
			helpers.assert_true(result.ok, "the save must succeed: " .. tostring(result.detail))
			helpers.assert_eq(state.files[TARGET_PATH], target, "the target is stored as sent")
			helpers.assert_eq(state.files[ports.installed_copy], SOURCE_KEYLAYOUT, "the record keeps the .keylayout")
			local symbols = state.files[ports.local_dir .. "composed/composed.xkb"]
			helpers.assert_true(type(symbols) == "string", "the XKB symbols are written")
			helpers.assert_true(symbols:find('"ERGOPTI_ELEVEN_LEVEL"', 1, true) ~= nil, "the eleven-level type")
			helpers.assert_true(symbols:find(", U03B1, ", 1, true) ~= nil, "the fifth level types alpha")
			helpers.assert_true(symbols:find("key <LCTL> { [ ISO_Level5_Shift ] };", 1, true) ~= nil,
				"Left Ctrl holds the fifth level")
			local types = state.files[ports.local_dir .. "composed/xkb_types.txt"]
			helpers.assert_true(types:find('type "ERGOPTI_ELEVEN_LEVEL"', 1, true) ~= nil, "the type is shipped beside them")

			helpers.assert_true(saved(registry, deps, { source = SOURCE, keylayout = SOURCE_KEYLAYOUT }).ok)
			helpers.assert_nil(state.files[TARGET_PATH], "a source saved without a target drops the old one")
			symbols = state.files[ports.local_dir .. "composed/composed.xkb"]
			helpers.assert_true(symbols:find("ELEVEN", 1, true) == nil, "the .keylayout is converted again")
			helpers.assert_true(saved(registry, deps, { source = SOURCE, target = target, keylayout = SOURCE_KEYLAYOUT }).ok)
			local removed
			registry.composer_remove(function(ok) removed = ok end, deps)
			helpers.assert_true(removed, "the removal must succeed")
			helpers.assert_nil(state.files[TARGET_PATH], "the removal deletes the target")
		end)
	end)

	helpers.describe("layout composer (" .. ports.name .. "): the manager bridge", function()
		-- The Linux page sends the source compiled straight to XKB; the bridge once dropped it,
		-- so the install converted the .keylayout and lost the levels it cannot hold.
		helpers.it("hands the page's converter target to the registry (direct-xkb-install)", function()
			local ManagerBridge = require("layouts.engine.manager_bridge")
			local registry, deps, state = fresh()
			local pushed, received = {}, {}
			local controller = ManagerBridge.new({
				registry = {
					snapshot = function() return registry.snapshot(deps) end,
					refresh = function(done) done() end,
					composer_save = function(payload, done)
						received[#received + 1] = payload
						return registry.composer_save(payload, done, deps)
					end,
				},
				push = function(name, payload) pushed[#pushed + 1] = { name = name, payload = payload } end,
				strings = function() return {} end,
				open_url = function() end,
				close = function() end,
				log = function() end,
			})
			helpers.assert_true(not controller.on_message({ action = "composer_save", source = SOURCE,
				target = { canonical = {} }, keylayout = SOURCE_KEYLAYOUT }), "a converter target is text")
			local target = target_text()
			helpers.assert_true(controller.on_message({ action = "composer_save", source = SOURCE, target = target,
				keylayout = SOURCE_KEYLAYOUT, use = false }))
			helpers.assert_eq(received[#received].target, target, "the target reaches the registry as sent")
			local result
			for _, item in ipairs(pushed) do if item.name == "composerResult" then result = item.payload end end
			if ports.platform == "linux" then
				helpers.assert_true(result.ok, "the save must succeed: " .. tostring(result.detail))
				helpers.assert_eq(state.files[TARGET_PATH], target, "the Linux host stores the page's target")
			else
				helpers.assert_true(not result.ok, "a converter target is refused off Linux")
			end
		end)

		-- The per-platform install rows of the tray moved to the layout manager
		-- (maintainer decision, 2026-12-20): the host declares which layouts it can
		-- install for all users or add to the input sources, and the bridge runs
		-- neither for a layout outside that declaration.
		helpers.it("runs a declared action only for the layouts the host declares (layout-manager-consolidation)", function()
			local ManagerBridge = require("layouts.engine.manager_bridge")
			local calls, pushed = {}, {}
			local snapshot = {
				platform = ports.platform,
				index = { layouts = { { id = "ergol" }, { id = "bepo" } } },
				installed = { ergol = { id = "ergol" }, bepo = { id = "bepo" } },
				capabilities = {
					install_system = { scope = "none", reason = "layout_manager.reason_system_install_linux" },
					add_source = { scope = "listed", ids = { "ergol" }, reason = "layout_manager.reason_add_source_linux" },
				},
			}
			local controller = ManagerBridge.new({
				registry = {
					snapshot = function() return snapshot end,
					refresh = function(done) done() end,
					add_source = function(id, done) calls[#calls + 1] = id; done(true, { id = id, enabled = true }) end,
				},
				push = function(name, payload) pushed[#pushed + 1] = { name = name, payload = payload } end,
				strings = function() return {} end,
				open_url = function() end,
				close = function() end,
				log = function() end,
			})
			helpers.assert_eq(ManagerBridge.page_state(snapshot, nil).capabilities, snapshot.capabilities,
				"the page receives the host's declaration")
			helpers.assert_true(controller.on_message({ action = "add_source", id = "ergol" }))
			helpers.assert_eq(calls, { "ergol" }, "a declared layout reaches the registry")
			helpers.assert_true(not controller.on_message({ action = "add_source", id = "bepo" }),
				"a layout outside the declaration is refused")
			helpers.assert_true(not controller.on_message({ action = "install_system", id = "ergol" }),
				"an action the host declares for no layout is refused")
			helpers.assert_eq(#calls, 1)
			local result
			for _, item in ipairs(pushed) do
				if item.name == "updateState" and item.payload.result then result = item.payload.result end
			end
			helpers.assert_eq(result.action, "add_source")
			helpers.assert_true(result.ok)
			helpers.assert_true(ManagerBridge.capability_covers({ scope = "all" }, "x"))
			helpers.assert_true(not ManagerBridge.capability_covers({ scope = "listed" }, "x"), "a list without ids covers nothing")
		end)

		helpers.it("routes the editor window's composer messages and pushes their results (layout-composer)", function()
			local ManagerBridge = require("layouts.engine.manager_bridge")
			local registry, deps = fresh()
			local pushed = {}
			local wrapper = {
				snapshot = function() return registry.snapshot(deps) end,
				refresh = function(done) done() end,
				composer_open = function(done) return registry.composer_open(done, deps) end,
				composer_save = function(payload, done) return registry.composer_save(payload, done, deps) end,
				composer_remove = function(done) return registry.composer_remove(done, deps) end,
			}
			local controller = ManagerBridge.new({
				registry = wrapper,
				push = function(name, payload) pushed[#pushed + 1] = { name = name, payload = payload } end,
				strings = function() return {} end,
				open_url = function() end,
				close = function() end,
				log = function() end,
			})
			helpers.assert_true(controller.on_message({ action = "composer_open" }))
			helpers.assert_eq(pushed[#pushed].name, "composerData")
			helpers.assert_true(not controller.on_message({ action = "composer_save", source = 5 }), "a save needs text")
			helpers.assert_true(not controller.on_message({ action = "composer_save", declaration = DECLARATION,
				keylayout = KEYLAYOUT, use = false }), "the retired composer page's declaration is no page message")
			helpers.assert_true(not controller.on_message({ action = "composer_save", declaration = DECLARATION,
				source = SOURCE, keylayout = KEYLAYOUT }), "a save carries no declaration beside its source")
			helpers.assert_true(not controller.on_message({ action = "composer_remove" }),
				"the removal is the composer check's, through the registry, never a page message")
			helpers.assert_true(controller.on_message({ action = "composer_save", source = SOURCE,
				emulation = EMULATION, keylayout = SOURCE_KEYLAYOUT }), "a source save with its table is routed")
			helpers.assert_true(not controller.on_message({ action = "composer_save", source = SOURCE,
				emulation = 5, keylayout = SOURCE_KEYLAYOUT }), "a table is text")
			helpers.assert_true(controller.on_message({ action = "composer_save", source = SOURCE,
				keylayout = SOURCE_KEYLAYOUT, use = false }), "a source save is routed")
			local result
			for _, item in ipairs(pushed) do if item.name == "composerResult" then result = item.payload end end
			helpers.assert_true(result and result.ok, "the save result reaches the page")
			helpers.assert_eq(result.action, "composer_save")
			local plain = { snapshot = wrapper.snapshot, refresh = wrapper.refresh }
			local limited = ManagerBridge.new({ registry = plain, push = function() end, strings = function() return {} end,
				open_url = function() end, close = function() end, log = function() end })
			helpers.assert_true(not limited.on_message({ action = "composer_open" }), "a registry without a composer refuses")
		end)
	end)

	-- (saved-layout-picker) A layout saved from the layout editor is listed by
	-- the « Layout to emulate » picker under its own name the next time it opens,
	-- and emulated from there (2026-12-21: « Ma disposition (d'après Ergopti) »
	-- was saved, then missing from the picker).
	helpers.describe("saved layout sources (" .. ports.name .. "): the emulation picker lists them", function()
		local FOLDER = ports.config_dir .. "layout_sources/"
		local COMPILED = FOLDER .. "source_fixture.compiled.json"

		--- A manager whose folder listing reads its in-memory disk.
		local function with_listing()
			local registry, deps, state = fresh()
			deps.read_bounded = function(path, max_bytes)
				local text = state.files[path]
				if text == nil then return nil, "absent" end
				if #text > max_bytes then return nil, "too_large" end
				return text, "ok"
			end
			deps.list_names = function(dir)
				local names, any = {}, false
				for path in pairs(state.files) do
					local name = path:sub(1, #dir) == dir and path:sub(#dir + 1) or nil
					if name and not name:find("/", 1, true) then names[#names + 1] = name; any = true end
				end
				if not any then return nil, nil end
				table.sort(names)
				return names, nil
			end
			return registry, deps, state
		end

		local function save(registry, deps, filename, text, compiled)
			local result
			registry.source_save({ filename = filename, text = text, compiled = compiled },
				function(ok, code, detail) result = { ok = ok, code = code, detail = detail } end, deps)
			return result
		end

		helpers.it("lists a source saved with its compiled form under its title, once however often it is saved", function()
			local registry, deps, state = with_listing()
			helpers.assert_eq(#registry.saved_sources(deps), 0, "no folder yet: nothing saved, no error")
			local compiled = { keylayout = SOURCE_KEYLAYOUT, emulation = EMULATION }
			for _ = 1, 2 do
				local result = save(registry, deps, "source_fixture.toml", SOURCE, compiled)
				helpers.assert_true(result.ok, tostring(result.code) .. " " .. tostring(result.detail))
			end
			helpers.assert_true(state.files[COMPILED] ~= nil, "the compiled form is kept beside the source")
			local entries = registry.saved_sources(deps)
			helpers.assert_eq(#entries, 1, "saving twice under one title lists it once")
			helpers.assert_eq(entries[1].name, "Source Fixture", "named by its title, not its file")
			helpers.assert_eq(entries[1].file, "source_fixture.toml")
			helpers.assert_true(entries[1].emulable, "it can be emulated")
			helpers.assert_true(not entries[1].composed, "not the emulated layout yet")
		end)

		helpers.it("emulates a saved source through the composer's slot", function()
			local registry, deps, state = with_listing()
			save(registry, deps, "source_fixture.toml", SOURCE, { keylayout = SOURCE_KEYLAYOUT, emulation = EMULATION })
			local result
			helpers.assert_true(registry.emulate_saved_source("source_fixture.toml", function(ok, code, detail, id)
				result = { ok = ok, code = code, detail = detail, id = id }
			end, deps))
			helpers.assert_true(result.ok, tostring(result.code) .. " " .. tostring(result.detail))
			helpers.assert_eq(result.id, "composed", "the composed layout is the one to choose")
			helpers.assert_eq(state.files[SOURCE_PATH], SOURCE, "the composer's slot holds the saved source")
			helpers.assert_eq(state.files[EMULATION_PATH], EMULATION, "and its emulation table")
			helpers.assert_true(registry.saved_sources(deps)[1].composed, "the picker can tick it as the one in force")
			local refused
			registry.emulate_saved_source("../escape.toml", function(ok) refused = ok end, deps)
			helpers.assert_eq(refused, false, "a name the folder does not list is refused")
		end)

		helpers.it("greys a source its driver cannot emulate, or saved without its compiled form, never omits it", function()
			local registry, deps, state = with_listing()
			helpers.assert_true(save(registry, deps, "source_fixture.toml", SOURCE, { refused = true }).ok)
			local entries = registry.saved_sources(deps)
			helpers.assert_eq(#entries, 1)
			helpers.assert_eq(entries[1].reason, "refused")
			helpers.assert_true(not entries[1].emulable)
			local refused
			registry.emulate_saved_source("source_fixture.toml", function(ok) refused = ok end, deps)
			helpers.assert_eq(refused, false, "a refused source is never emulated")
			-- A save without the compiled form drops the older one: it belonged to another text.
			helpers.assert_true(save(registry, deps, "source_fixture.toml", SOURCE, nil).ok)
			helpers.assert_nil(state.files[COMPILED], "the stale compiled form is removed")
			helpers.assert_eq(registry.saved_sources(deps)[1].reason, "not_compiled")
			state.files[FOLDER .. "broken.toml"] = "format = "
			entries = registry.saved_sources(deps)
			helpers.assert_eq(#entries, 2, "an unreadable source is listed too")
			for _, entry in ipairs(entries) do
				if entry.file == "broken.toml" then helpers.assert_eq(entry.reason, "unreadable") end
			end
			local invalid = save(registry, deps, "source_fixture.toml", SOURCE, { refused = true, keylayout = "x" })
			helpers.assert_eq(invalid.ok, false, "a compiled form is refused alone or text alone")
			invalid = save(registry, deps, "layers.toml", "[_meta]\n", { refused = true })
			helpers.assert_eq(invalid.ok, false, "only a layout source carries a compiled form")
		end)
	end)
end
