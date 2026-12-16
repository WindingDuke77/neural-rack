-- Settings: look of the app (per player, client convars) and the rack's name.
local function settingRow(parent, title, body, build)
    local s = NRUI.S
    local row = NRUI.Blank(parent)
    row:Dock(TOP) row:DockMargin(0, 0, 0, s(14)) row:SetTall(s(48))
    local ctl = NRUI.Blank(row) ctl:Dock(RIGHT) ctl:SetWide(s(360))
    build(ctl)
    NRUI.Text(row, { text = title, weight = 500, dock = TOP })
    NRUI.Text(row, { text = body, size = "small", color = "textDim", dock = TOP, margin = { 0, 2, 0, 0 } })
end

NRACK.App.RegisterPage("settings", { title = "Settings", icon = "settings", order = 200, build = function(parent, ctx)
    local p = NRUI.SectionPanel(parent, { title = "Appearance", dock = TOP, margin = { 0, 0, 0, 16 } })
    settingRow(p, "Theme", "Dark suits a server room; light is easier in daylight maps.", function(c)
        NRUI.Segmented(c, { dock = RIGHT, value = GetConVar("nrack_ui_theme"):GetString(), options = { { "dark", "Dark" }, { "light", "Light" } }, onChange = function(v) RunConsoleCommand("nrack_ui_theme", v) end })
    end)
    settingRow(p, "Accent colour", "Buttons, selected items and links.", function(c)
        NRUI.Segmented(c, { dock = RIGHT, value = GetConVar("nrack_ui_accent"):GetString(), options = { { "blue", "Blue" }, { "green", "Green" }, { "violet", "Violet" }, { "orange", "Orange" } }, onChange = function(v) RunConsoleCommand("nrack_ui_accent", v) end })
    end)
    settingRow(p, "UI size", "Scales the whole app. 100% fits 1080p; it already grows with your resolution.", function(c)
        local val = GetConVar("nrack_ui_scale"):GetInt()
        local lbl = NRUI.Text(c, { text = val .. "%", dock = RIGHT, wide = 50, align = 6 })
        NRUI.Slider(c, { dock = FILL, margin = { 0, 13, 12, 13 }, min = 80, max = 130, step = 5, value = val, onChange = function(v, dragging)
            lbl:SetText(v .. "%")
            if not dragging then RunConsoleCommand("nrack_ui_scale", tostring(v)) end
        end })
    end)

    local r = NRUI.SectionPanel(parent, { title = "Rack", dock = TOP, margin = { 0, 0, 0, 16 } })
    settingRow(r, "Rack name", "Shown on the rack's name plate and in this app. Press Enter to save.", function(c)
        NRUI.Input(c, { dock = FILL, margin = { 0, 6, 0, 6 }, value = IsValid(ctx.rack) and ctx.rack:GetRackName() or "", placeholder = "Rack name",
            onEnter = function(v)
                local n = string.Trim(v)
                if n == "" then return NRUI.Toast("A rack name cannot be empty.", "warn") end
                ctx.send("rename", { name = n:sub(1, 32) })
            end })
    end)

    if itemstore then
        settingRow(r, "Pick up rack", "Puts the rack, with everything mounted and cabled inside, into your inventory. Cables to other racks are unplugged.", function(c)
            NRUI.Btn(c, { text = "Pick up into inventory", dock = RIGHT, margin = { 0, 6, 0, 6 }, onClick = function()
                NRUI.Confirm({ title = "Pick up this rack?", message = "Uncollected money is paid to you first and running contracts end. Drop it from your inventory to place it again.",
                    confirmText = "Pick up", onConfirm = function() ctx.send("stow") timer.Simple(0.3, function() if not IsValid(ctx.rack) then NRACK.App.Close() end end) end })
            end })
        end)
    end

    local k = NRUI.SectionPanel(parent, { title = "Keys and commands", dock = TOP })
    NRUI.KV(k, { dock = TOP, rows = {
        { "Open this app", "E on the rack" },
        { "Take a device out", "Look at it and hold " .. string.upper(tostring(NRACK.GetConfig("PullKey") or "G")) },
        { "Put a device in", "Carry it, aim at a free U, let go" },
        { "Cable tool", "LMB plug · RMB cancel or unplug · R cable type" },
        { "Chat commands", "!nrack help" },
        { "Server config (admins)", "!nrack config" },
    } })
end })
