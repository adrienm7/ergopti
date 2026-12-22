--- tests/unit/ai/engine/runtime/test_scope_native_ack.lua

local helpers = require("tests.helpers")

local function isolated(names, body)
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name]; package.loaded[name] = nil end
	local ok, err = pcall(body)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

--- The real renderer over a GTK window that obeys the returned state.
--- @return table renderer
--- @return table window
--- @return table gtk { visible, refuse = hide() changes nothing, raises, on_hide, on_show, refuse_show }.
local function gtk_renderer()
	local gtk = { visible = true, refuse = true }
	local noop = function() end
	local window = setmetatable({
		get_screen = function() return { get_rgba_visual = function() return nil end } end,
		get_visible = function() return gtk.visible end,
		show_all = function()
			if gtk.on_show then gtk.on_show() end
			gtk.visible = true
			if gtk.refuse_show then return false end
		end,
		hide = function()
			if gtk.raises then error("GTK refusal") end
			if gtk.refuse then return end
			if gtk.on_hide then gtk.on_hide() end
			gtk.visible = false
		end,
	}, { __index = function() return noop end })
	local renderer = require("core.ui.adapters.graphics_renderer")
	renderer._set_binding_for_test({ Gtk = { Window = function() return window end },
		Pango = { FontDescription = { from_string = function() return { set_size = noop } end } },
		PangoCairo = { create_layout = function() return { set_font_description = noop,
			set_text = noop, get_pixel_size = function() return 10, 10 end } end },
		cairo = { Context = { create = noop }, ImageSurface = { create = noop }, Region = { create = noop } },
	})
	return renderer, window, gtk
end

helpers.describe("LLM scope native acknowledgements", function()
	for _, kind in ipairs({ "api_ollama", "api_remote" }) do
		helpers.it("retains " .. kind .. " ownership when transport cancellation refuses", function()
			isolated({ "core.network.adapters.http_client", "ai.engine.api." .. kind }, function()
				local refused, cancellations, completions = true, 0, 0
				package.loaded["core.network.adapters.http_client"] = {
					post = function() return true end,
					postStream = function() return true end,
					cancel = function() cancellations = cancellations + 1; return not refused end,
				}
				local backend = require("ai.engine.api." .. kind)
				local target = kind == "api_ollama" and "http://127.0.0.1:11434"
					or { provider = "cerebras", token = "secret", model = "model", base_url = "" }
				backend.chat(target, "model", {{role = "user", content = "hello"}}, {}, nil,
					function() completions = completions + 1 end)
				helpers.assert_true(backend.is_active())
				helpers.assert_eq(backend.cancel(), false)
				helpers.assert_true(backend.is_active(), "unacknowledged transport remains owned")
				helpers.assert_eq(completions, 0)
				helpers.assert_eq(backend.chat(target, "other", {}, {}, nil, function() end), false,
					"a refused cancellation must not be replaced by another request")
				refused = false
				helpers.assert_true(backend.cancel())
				helpers.assert_eq(cancellations, 3)
				helpers.assert_eq(backend.is_active(), false)
			end)
		end)
	end

	helpers.it("retains an offer when its actual renderer refuses to hide", function()
		isolated({ "core.ui.ui.tooltip.llm", "ai.engine.settings.display_settings" }, function()
			package.loaded["ai.engine.settings.display_settings"] = { get = function() return false end }
			local overlay = require("core.ui.ui.tooltip.llm")
			local refused = true
			overlay.init({ style = {}, renderer = {
				show = function() return true end,
				hide = function() return not refused end,
			} })
			helpers.assert_true(overlay.show({{ to_type = "word" }}, {}))
			helpers.assert_eq(overlay.hide(), false)
			helpers.assert_true(overlay.is_showing())
			refused = false
			helpers.assert_true(overlay.hide())
			helpers.assert_eq(overlay.is_showing(), false)
		end)
	end)

	helpers.it("requires native GTK hide readback and retains a failed window for retry", function()
		isolated({ "core.ui.adapters.graphics_renderer", "core.ui.engine.tooltip.layout", "core.ui.engine.tooltip.tint" }, function()
			package.loaded["core.ui.engine.tooltip.layout"] = { compute_position = function() return { x = 0, y = 0 } end }
			package.loaded["core.ui.engine.tooltip.tint"] = { mix = function() return {} end }
			local renderer, window, gtk = gtk_renderer()
			local options = { style = {
				fonts = { main = "sans" }, sizes = { main = 12 },
				-- Every key the shipped config requires (core/ui/ui/tooltip/config.lua), the
				-- shortcut column's two included.
				layout = { pad_x = 1, pad_y = 1, line_spacing = 1, label_gap = 1, llm_max_content_width = 100 },
				positioning = {}, tint = {}, colors = { bg = {} },
			} }
			helpers.assert_true(renderer.show({{ text = "offer" }}, options))
			local during_show
			gtk.on_show = function() during_show = { renderer.destroy(), renderer.hide() } end
			helpers.assert_true(renderer.show({{ text = "offer" }}, options))
			helpers.assert_eq(during_show, { false, false }, "a draw must retain its native window until it finishes")
			gtk.on_show = function() error("draw failed") end
			local called = pcall(renderer.show, { { text = "offer" } }, options)
			helpers.assert_eq(called, false)
			gtk.on_show = nil
			gtk.refuse_show = true
			helpers.assert_eq(renderer.show({ { text = "offer" } }, options), false,
				"an explicit native refusal must not acknowledge a completed draw")
			gtk.refuse_show = false
			for _, method in ipairs({ "resize", "move", "queue_draw" }) do
				local original = window[method]
				window[method] = function() return false end
				helpers.assert_eq(renderer.show({ { text = "offer" } }, options), false, method .. " refusal must propagate")
				window[method] = original
			end
			helpers.assert_true(renderer.show({ { text = "offer" } }, options), "draw ownership is released after exceptions")
			-- Following the caret moves the drawn window and draws nothing again.
			local moved_to, shown = nil, 0
			window.move = function(_, x, y) moved_to = { x, y } end
			gtk.on_show = function() shown = shown + 1 end
			package.loaded["core.ui.engine.tooltip.layout"].compute_position = function(anchor, size, screen)
				return { x = anchor.x, y = anchor.y + size.h + screen.h }
			end
			options.screen = { x = 0, y = 0, w = 100, h = 1000 }
			helpers.assert_true(renderer.show({ { text = "offer" } }, setmetatable({ anchor = { x = 1, y = 1 } }, { __index = options })))
			shown = 0
			helpers.assert_true(renderer.move({ type = "caret", x = 40.6, y = 7, h = 18 }))
			helpers.assert_eq(moved_to[1], 41)
			helpers.assert_eq(renderer.position(), { x = moved_to[1], y = moved_to[2] })
			helpers.assert_eq(shown, 0, "a move is not a draw")
			window.move = function() return false end
			helpers.assert_eq(renderer.move({ type = "caret", x = 90, y = 7, h = 18 }), false, "a refused move is reported")
			helpers.assert_eq(renderer.position().x, 41, "and leaves the last place")
			window.move, gtk.on_show, options.screen = nil, nil, nil
			helpers.assert_eq(renderer.hide(), false, "a void hide call does not prove the window disappeared")
			helpers.assert_true(renderer.is_visible())
			gtk.raises = true
			helpers.assert_eq(renderer.hide(), false)
			gtk.raises, gtk.refuse = false, false
			local nested
			gtk.on_hide = function() nested = { renderer.destroy(), renderer.show({ { text = "new" } }, options), renderer.hide() } end
			helpers.assert_true(renderer.hide())
			helpers.assert_eq(nested, { false, false, false }, "a hide callback cannot replace or retire the native window")
			helpers.assert_eq(renderer.is_visible(), false)
			helpers.assert_eq(renderer.move({ type = "caret", x = 1, y = 1, h = 1 }), false, "a hidden preview follows nothing")
			local destroy_calls = 0
			nested = nil
			window.destroy = function()
				destroy_calls = destroy_calls + 1
				if destroy_calls == 1 then return false end
				if destroy_calls == 2 then error("GTK destroy refused") end
				nested = { renderer.hide(), renderer.show({}, {}), renderer.destroy() }
			end
			helpers.assert_eq(renderer.destroy(), false, "a refused destroy keeps the native owner for retry")
			helpers.assert_eq(renderer.destroy(), false, "a throwing destroy keeps the native owner for retry")
			helpers.assert_true(renderer.destroy())
			helpers.assert_eq(destroy_calls, 3)
			helpers.assert_eq(nested, { false, false, false }, "destroy owns the window through reentrant callbacks")
		end)
	end)
end)
