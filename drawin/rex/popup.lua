-- popup.lua: three-state popup factory.
-- Cmd-bound toggle: opens the tool in a floating layer if it is not open,
-- minimizes the layer if it is showing, and restores it if it is minimized.
-- No keep-alive: quitting the tool (q) closes the layer too.

local M = {}
local SHELL = "com.superlogical.terminal.shell"
local TERMINAL = "com.superlogical.terminal"

-- find returns the floating layer holding a block labelled name,
-- and whether that layer is minimized.
local function find(name)
	local view, err = rex.session.view {}
	if err ~= nil or view == nil then error(err or "view failed", 0) end

	for _, w in ipairs(view.windows or {}) do
		for _, l in ipairs(w.layers or {}) do
			if l.kind ~= "tiled" then
				for _, b in ipairs(l.blocks or {}) do
					if b.label == name then
						return l, l.state == "minimized"
					end
				end
			end
		end
	end

	return nil, false
end

function M.toggle(name, command, bounds)
	bounds = bounds or { 0.05, 0.05, 0.9, 0.9 }
	rex.action {
		name = name,
		title = name .. " (Toggle)",
		run = function (ctx)
			local layer, minimized = find(name)

			-- Already open: minimize it, or bring it back
			if layer ~= nil then
				local _, e = rex.session.set_layer_state {
					layer_id = layer.layer_id,
					state = minimized and "normal" or "minimized",
					focus = minimized
				}
				if e then error(e, 0) end
				return
			end

			-- Not open: start it in the focused pane's working directory
			local r = rex.block.call(TERMINAL, "pwd", { block_id = ctx.block_id })
			local cwd = r and r.pwd and (r.pwd:gsub("^file://[^/]*", ""))
			local _, e = rex.session.new_layer {
				bounds = bounds,
				focus = true,
				layout = rex.layout.block {
					flavor = SHELL,
					label = name,
					options = {
						command = command,
						cwd = cwd,
						interactive = true
					}
				}
			}
			if e then error(e, 0) end
		end
	}
end

return M
