-- popup.lua: three-state popup factory.
-- Cmd-bound toggle: opens the tool in a floating layer if it is not open,
-- minimizes the layer if it is showing, and restores it if it is minimized.
-- No keep-alive: quitting the tool (q) closes the layer too.

local M = {}
local SHELL = "com.superlogical.terminal.shell"
local TERMINAL = "com.superlogical.terminal"
local BOUNDS = { 0.05, 0.05, 0.9, 0.9 }

-- current_window returns the tab the action applies to: the one holding the
-- focused block, or else the session's active tab.
local function current_window(ctx)
	local view = rex.session.view {}
	for _, w in ipairs(view.windows or {}) do
		for _, l in ipairs(w.layers or {}) do
			for _, b in ipairs(l.blocks or {}) do
				if b.block_id == ctx.block_id then return view, w.window_id end
			end
		end
	end
	return view, view.active_window_id
end

-- open_layers returns the open popups of one tab by label, as
-- { layer_id, minimized }.
local function open_layers(view, window_id)
	local open = {}
	for _, w in ipairs(view.windows or {}) do
		if w.window_id == window_id then
			for _, l in ipairs(w.layers or {}) do
				if l.kind ~= "tiled" then
					for _, b in ipairs(l.blocks or {}) do
						open[b.label] = { layer_id = l.layer_id, minimized = l.state == "minimized" }
					end
				end
			end
		end
	end
	return open
end

-- refocus_later focuses a layer again once the action has returned.
-- Closing the picker gives keyboard focus back to the pane that had it
-- before, which overrides a focus change made while the action still runs.
-- Actions get no PATH to rex, so the binary is looked up by hand. A session
-- on another server is reached through that server's label.
local rex_bin
local function refocus_later(ctx, layer_id)
	if ctx.session_id == nil then return end
	if rex_bin == nil then
		local r = rex.exec({ "sh", "-c",
			"find /Users/*/Library/Application\\ Support/com.superlogical.rex/RexServer/Versions/Current " ..
			"-path '*/MacOS/rex' 2>/dev/null | head -n 1" })
		rex_bin = r and (r.stdout:gsub("%s+$", "")) or ""
	end
	if rex_bin == "" then return end

	local code = ("rex.sleep(0.3) rex.session.set_layer_state{layer_id=%q, state=\"normal\", focus=true}")
		:format(layer_id)
	local argv = { rex_bin }
	if ctx.server ~= nil then
		table.insert(argv, "-S")
		table.insert(argv, ctx.server)
	end
	for _, v in ipairs({ "do", "-s", ctx.session_id, "-e", code }) do
		table.insert(argv, v)
	end
	-- Reaching another server goes over ssh, which needs HOME to find its config
	rex.exec.start(argv, { detach = true, env = { HOME = rex_bin:match("^(.-)/Library/") or "" } })
end

-- minimize_others minimizes every open popup except the one named keep,
-- so only one popup shows at a time.
local function minimize_others(open, keep)
	local done = {}
	for label, o in pairs(open) do
		if label ~= keep and not o.minimized and not done[o.layer_id] then
			done[o.layer_id] = true
			local _, e = rex.session.set_layer_state { layer_id = o.layer_id, state = "minimized" }
			if e then rex.log("warn", "minimize " .. label .. " failed: " .. e) end
		end
	end
end

-- toggle implements the three states for one named popup, and returns
-- whether it minimized the popup, with the layer's ID.
local function toggle(ctx, name, command)
	local view, window_id = current_window(ctx)
	local layers = open_layers(view, window_id)
	local open = layers[name]

	-- Already open: minimize it, or bring it back
	if open ~= nil then
		local _, e = rex.session.set_layer_state {
			layer_id = open.layer_id,
			state = open.minimized and "normal" or "minimized",
			focus = open.minimized
		}
		if e then error(e, 0) end
		if open.minimized then minimize_others(layers, name) end
		return not open.minimized, open.layer_id
	end

	-- Not open: start it in the focused pane's working directory
	local r = rex.block.call(TERMINAL, "pwd", { block_id = ctx.block_id })
	local cwd = r and r.pwd and (r.pwd:gsub("^file://[^/]*", ""))
	local made, e = rex.session.new_layer {
		bounds = BOUNDS,
		focus = true,
		window_id = window_id,
		layout = rex.layout.block {
			flavor = SHELL,
			label = name,
			options = { command = command, cwd = cwd, interactive = true }
		}
	}
	if e then error(e, 0) end
	minimize_others(layers, name)
	return false, made.layer_id
end

function M.toggle(name, command)
	rex.action {
		name = name,
		title = name .. " (Toggle)",
		run = function (ctx)
			toggle(ctx, name, command)
		end
	}
end

-- M.pick defines an action that shows a picker first: choosing an item
-- toggles the popup named after it. When exactly one item is open, the
-- picker is skipped and that one is toggled.
-- items is a list of { id, command }, where command is the argv to run.
function M.pick(name, title, items)
	local commands, ids = {}, {}
	for _, it in ipairs(items) do
		commands[it.id] = it.command
		table.insert(ids, it.id)
	end

	rex.action {
		name = name,
		title = title,
		args = { id = "string?" },
		run = function (ctx, args)
			local id = args.id

			-- Only one open: toggle it without asking
			if id == nil then
				local open, count = open_layers(current_window(ctx)), 0
				for item in pairs(commands) do
					if open[item] ~= nil then
						id = item
						count = count + 1
					end
				end
				if count ~= 1 then id = nil end
			end

			local asked = false
			if id == nil then
				id = rex.ui.pick { title = title, items = ids }
				if id == nil then return end
				asked = true
			end

			local minimized, layer_id = toggle(ctx, id, commands[id])
			if asked and not minimized then
				refocus_later(ctx, layer_id)
			end
		end
	}
end

return M
