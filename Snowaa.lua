-- Snowaa / PvP 1.0  •  Luau, cliente. Sin descargas ni librerías externas.
-- T: siguiente    P: parar    Ctrl derecho: panel    Y: alternar cámara
-- Empieza desactivado. La recompensa y los impactos dependen del juego.
local Players = game:GetService("Players")
local Run = game:GetService("RunService")
local Input = game:GetService("UserInputService")
local Gui = game:GetService("GuiService")
local me = Players.LocalPlayer
assert(me, "Snowaa necesita el cliente local")
local pg = me:WaitForChild("PlayerGui")
local name = "Snowaa_PvP_1"
local old = pg:FindFirstChild(name)
if old then
    local done = old:FindFirstChild("Shutdown")
    if done and done:IsA("BindableEvent") then
        done:Fire()
        Run.Heartbeat:Wait()
    end
    old:Destroy()
end
local previousHUD = pg:FindFirstChild(name .. "_HUD")
if previousHUD then
    previousHUD:Destroy()
end

local B, W = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
local px = UDim2.fromOffset
local function make(kind, parent, props)
    local x = Instance.new(kind)
    for k, v in pairs(props) do
        x[k] = v
    end
    x.Parent = parent
    return x
end
local ui = make("ScreenGui", pg, {
    Name = name,
    DisplayOrder = 90,
    ResetOnSpawn = false,
    ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
local overlay = make("ScreenGui", pg, {
    Name = name .. "_HUD",
    DisplayOrder = 89,
    ResetOnSpawn = false,
    ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
local quit = make("BindableEvent", ui, { Name = "Shutdown" })
local links = {}
local function listen(event, f)
    table.insert(links, event:Connect(f))
end
local opt = {
    aim = false,
    silent = false,
    hunt = false,
    ring = false,
    radar = false,
    leadDot = false,
    retain = true,
    los = true,
    autoHit = true,
    cap = 250,
    radius = 25,
    follow = 6,
    lead = 80,
    smooth = 20,
    limit = 30,
    maxTime = 25,
    gap = 0,
    priority = 1,
    combo = 1,
}
local order = { "Mira", "Distancia", "Vida %", "Bounty" }
local chains = { "Solo M1", "Z X C", "X Z C", "C X Z V", "Z X V C" }
local target, since, message, untilTime = nil, 0, "", 0
local skipped, ignored, counters = {}, {}, {}
local moving, pressed, activeTool, savedPos, lastPos
local nextHit, nextSkill, nextMove, chainIndex, releaseAt = 0, 0, 0, 1, 0
local frozen, disposed, attackText = false, false, ""
local redraw = function() end
local function notice(s)
    message, untilTime = s, os.clock() + 2.2
end
local function getPlayers()
    return Players:GetPlayers()
end
local function partData(p)
    local ch = p.Character
    if not ch or not ch.Parent then
        return nil
    end
    local h, r = ch:FindFirstChildOfClass("Humanoid"), ch:FindFirstChild("HumanoidRootPart")
    if h and r and h.Health > 0 and h.MaxHealth > 0 then
        return ch, h, r
    end
    return nil
end
local function stat(p, folder, key)
    local f = p:FindFirstChild(folder)
    local value = f and f:FindFirstChild(key)
    if value and (value:IsA("IntValue") or value:IsA("NumberValue")) then
        return value.Value
    end
    return nil
end
local function bounty(p)
    return stat(p, "leaderstats", "Bounty/Honor")
        or stat(p, "leaderstats", "Bounty")
        or stat(p, "leaderstats", "Honor")
end
local function team(p)
    return p.Team and p.Team.Name or ""
end
local function safe(p, ch)
    return ch:FindFirstChildOfClass("ForceField")
        or ch:GetAttribute("SafeZone") == true
        or p:GetAttribute("InSafeZone") == true
        or p:GetAttribute("PvpDisabled") == true
end
local function localBlock(ch)
    if safe(me, ch) then
        return "Protección activa"
    end
    local main = pg:FindFirstChild("Main")
    if not main or (main:IsA("ScreenGui") and not main.Enabled) then
        return nil
    end
    for _, k in ipairs({ "SafeZone", "PvpDisabled", "PvPDisabled" }) do
        local item = main:FindFirstChild(k)
        if item and item:IsA("GuiObject") and item.Visible then
            return k == "SafeZone" and "Zona segura" or "PvP desactivado"
        end
    end
    return nil
end
local function hp(h)
    return math.clamp(h.Health / h.MaxHealth, 0, 1)
end
local function project(cam, pos)
    local v, on = cam:WorldToViewportPoint(pos)
    return Vector2.new(v.X, v.Y), on and v.Z > 0
end
local function radius(cam)
    local size = cam.ViewportSize
    return math.min(size.X, size.Y) * opt.radius / 100
end
local function clearPath(ch, other, a, b)
    local ray = RaycastParams.new()
    ray.FilterType = Enum.RaycastFilterType.Exclude
    ray.FilterDescendantsInstances = { ch, other }
    ray.IgnoreWater = true
    ray.RespectCanCollide = true
    return not workspace:Raycast(a, b - a, ray)
end
local function predict(root)
    local d = root.AssemblyLinearVelocity * (opt.lead / 1000)
    if d.Magnitude > 20 then
        d = d.Unit * 20
    end
    return root.Position + d
end
local function rank(row)
    if opt.priority == 2 then
        return row.dist
    end
    if opt.priority == 3 then
        return row.hp
    end
    if opt.priority == 4 then
        return -(row.bounty or -1)
    end
    return row.offset
end
local function earlier(a, b)
    if not b then
        return true
    end
    local x, y = rank(a), rank(b)
    if x ~= y then
        return x < y
    end
    if a.dist ~= b.dist then
        return a.dist < b.dist
    end
    return a.p.UserId < b.p.UserId
end

-- La caza usa la herramienta ya equipada. Se liberan todas las entradas al parar.
local keyboard
local function release()
    if pressed then
        local k = pressed
        pressed = nil
        pcall(function()
            keyboard:SendKey(false, k, false)
        end)
    end
    if activeTool then
        local tool = activeTool
        activeTool = nil
        pcall(function()
            tool:Deactivate()
        end)
    end
end
local function restore()
    if savedPos and savedPos.obj.Parent and savedPos.obj.Value == lastPos then
        savedPos.obj.Value = savedPos.value
    end
    savedPos, lastPos = nil, nil
end
local function halt()
    release()
    restore()
    if moving and moving.Parent then
        moving:Move(Vector3.zero, false)
    end
    moving = nil
end
local function selectRow(row, now)
    if not row or not target or target.ch ~= row.ch then
        halt()
        since, chainIndex, nextSkill, nextHit = now, 1, now + 0.2, now + 0.1
    end
    target = row
end
local linkedAim = false
local resetHUD = function() end
local function stop()
    opt.aim, opt.silent, opt.hunt, opt.ring, opt.radar, opt.leadDot = false, false, false, false, false, false
    frozen, linkedAim = false, false
    selectRow(nil, os.clock())
    resetHUD()
    redraw()
end
local function skip()
    if target then
        skipped[target.p.UserId] = os.clock() + 8
        selectRow(nil, os.clock())
        notice("Omitido 8 s")
    else
        table.clear(skipped)
        notice("Nueva búsqueda")
    end
end
local function ignore()
    if not target then
        notice("Sin rival seleccionado")
        return
    end
    ignored[target.p.UserId] = true
    selectRow(nil, os.clock())
    notice("Rival excluido")
end
local function change(key, value)
    if key == "combo" and value > 1 and not keyboard then
        local ok, v = pcall(function()
            return Input:CreateVirtualInput()
        end)
        if not ok or not v then
            notice("Teclas no disponibles · solo M1")
            return
        end
        keyboard = v
    end
    if key == "aim" or key == "silent" then
        linkedAim = false
    end
    if key == "aim" and value then
        opt.silent = false
    end
    if key == "silent" and value then
        opt.aim = false
    end
    if key == "hunt" and value and not opt.aim and not opt.silent then
        opt.aim = true
        linkedAim = true
    end
    if key == "hunt" then
        frozen = false
        since = os.clock()
        if not value then
            if linkedAim then
                opt.aim = false
                linkedAim = false
            end
            halt()
        end
    end
    if key == "combo" or key == "autoHit" then
        release()
        chainIndex = 1
    end
    if key == "priority" or key == "retain" then
        selectRow(nil, os.clock())
    end
    opt[key] = value
    if not opt.silent then
        restore()
    end
    redraw()
end
local function mouseValue(tool)
    local v = tool and tool:FindFirstChild("MousePos")
    if v and v:IsA("Vector3Value") then
        return v
    end
    return nil
end
local function writePoint(v, point)
    if not savedPos or savedPos.obj ~= v then
        restore()
        savedPos = { obj = v, value = v.Value }
    elseif v.Value ~= lastPos then
        savedPos.value = v.Value
    end
    v.Value = point
    lastPos = v.Value
end
local function chase(h, r, tool, row, now)
    local vec = row.r.Position - r.Position
    local floor = Vector3.new(vec.X, 0, vec.Z)
    if floor.Magnitude > opt.follow + 1 then
        h:Move(floor.Unit, false)
        moving = h
    elseif moving then
        moving:Move(Vector3.zero, false)
        moving = nil
    end
    if math.abs(vec.Y) > 4 and math.abs(vec.Y) < 10 and floor.Magnitude < 14 and now >= nextMove then
        h.Jump = true
        nextMove = now + 1
    end
    if not tool then
        return "Equipa una herramienta"
    end
    if not opt.autoHit then
        return "Seguimiento"
    end
    if vec.Magnitude > math.max(11, opt.follow + 4) then
        return "Acercando"
    end
    if not tool.Enabled or pressed or activeTool then
        return "En combate"
    end
    if opt.combo > 1 and keyboard and now >= nextSkill then
        local keys = chains[opt.combo]:gsub(" ", "")
        local key = Enum.KeyCode[keys:sub(chainIndex, chainIndex)]
        if pcall(function()
            keyboard:SendKey(true, key, false)
        end) then
            pressed, releaseAt = key, now + 0.14
            chainIndex = chainIndex % #keys + 1
            nextSkill = now + (chainIndex == 1 and 6 or 0.85)
            nextHit = now + 0.55
            return "Combo " .. key.Name
        end
        change("combo", 1)
        notice("Teclas bloqueadas · solo M1")
    end
    if now >= nextHit then
        nextHit = now + 0.36
        if pcall(function()
            tool:Activate()
        end) then
            activeTool, releaseAt = tool, now + 0.09
        else
            return "M1 no disponible"
        end
    end
    return "Ataque básico"
end

-- Interfaz. Toda la paleta se reduce a B y W.
local function frame(p, n, x, y, w, h, c)
    return make(
        "Frame",
        p,
        { Name = n, Position = px(x, y), Size = px(w, h), BorderSizePixel = 0, BackgroundColor3 = c or B }
    )
end
local function line(p, thickness, color)
    return make(
        "UIStroke",
        p,
        { Color = color or W, Thickness = thickness or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }
    )
end
local function round(p, r)
    return make("UICorner", p, { CornerRadius = UDim.new(0, r) })
end
local function label(p, s, x, y, w, h, size, left)
    return make("TextLabel", p, {
        Name = "Label",
        Text = s,
        TextColor3 = W,
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamMedium,
        TextSize = size,
        TextXAlignment = left and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center,
        Position = px(x, y),
        Size = px(w, h),
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
end
local function button(p, s, x, y, w, h, f, filled)
    local obj = make("TextButton", p, {
        Name = s,
        Text = s,
        TextColor3 = filled and B or W,
        BackgroundColor3 = filled and W or B,
        AutoButtonColor = false,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        Position = px(x, y),
        Size = px(w, h),
    })
    round(obj, 7)
    obj.Activated:Connect(f)
    return obj
end
local function inverse(obj, on)
    obj.TextColor3 = on and B or W
    obj.BackgroundColor3 = on and W or B
end
local circle = frame(overlay, "FOV", 0, 0, 1, 1)
circle.AnchorPoint = Vector2.new(0.5, 0.5)
circle.BackgroundTransparency = 1
circle.Position = UDim2.fromScale(0.5, 0.5)
circle.Visible = false
round(circle, 9999)
line(circle, 1.5)
local point = frame(overlay, "Prediction", 0, 0, 9, 9, W)
point.AnchorPoint = Vector2.new(0.5, 0.5)
point.Visible = false
point.Rotation = 45
line(point, 2, B)

local panel = frame(ui, "Panel", 12, 12, 352, 430)
panel.Active = true
round(panel, 15)
line(panel, 1.5)
local header = frame(panel, "Header", 10, 2, 244, 50)
header.Active = true
for i = 0, 2 do
    local slash = frame(header, "Mark", 11 + i * 7, 14, 4, 22, W)
    slash.Rotation = 25
end
local title = label(header, "Snowaa", 44, 1, 117, 46, 25, true)
title.Font = Enum.Font.GothamBlack
local badge = label(header, "P V P", 166, 13, 51, 23, 11)
badge.Font = Enum.Font.GothamBold
round(badge, 6)
line(badge)
local quick = frame(ui, "Quick", 12, 12, 261, 76)
quick.Visible = false
quick.Active = true
round(quick, 10)
line(quick)
local quickText = label(quick, "Snowaa", 10, 0, 241, 31, 12, true)
quickText.Active = true
local function minimize()
    panel.Visible = not panel.Visible
    quick.Visible = not panel.Visible
end
button(panel, "−", 259, 5, 42, 42, minimize).TextSize = 24
local function clean()
    if disposed then
        return
    end
    disposed = true
    stop()
    Run:UnbindFromRenderStep(name)
    for _, c in ipairs(links) do
        c:Disconnect()
    end
    overlay:Destroy()
end
button(panel, "×", 303, 5, 42, 42, function()
    clean()
    ui:Destroy()
end).TextSize = 22
listen(quit.Event, clean)
listen(ui.Destroying, clean)
button(quick, "Snowaa", 6, 31, 80, 39, minimize, true)
button(quick, "Saltar", 90, 31, 78, 39, skip)
button(quick, "PARAR", 172, 31, 83, 39, stop, true)

local pages, tabs, heights, refreshers = {}, {}, {}, {}
local function page(n)
    for i, p in ipairs(pages) do
        p.Visible = i == n
        inverse(tabs[i], i == n)
    end
end
for i, s in ipairs({ "Mira", "Caza", "Rivales" }) do
    tabs[i] = button(panel, s, 12 + (i - 1) * 111, 55, 106, 36, function()
        page(i)
    end)
    pages[i] = make("ScrollingFrame", panel, {
        Name = "Tab" .. i,
        Position = px(9, 101),
        Size = UDim2.new(1, -18, 1, -188),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = W,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        CanvasSize = px(0, 0),
        Visible = i == 1,
    })
    heights[i] = 0
end
local function row(i, s)
    local f = frame(pages[i], s, 3, heights[i], 324, 48)
    heights[i] += 49
    pages[i].CanvasSize = px(0, heights[i] + 1)
    local l = label(f, s, 4, 0, 177, 48, 14, true)
    return f, l
end
local function toggle(i, s, key)
    local f = row(i, s)
    local btn = button(f, "", 0, 2, 324, 44, function()
        change(key, not opt[key])
    end)
    btn.BackgroundTransparency = 1
    btn.Name = key
    local sw = frame(btn, "Switch", 265, 10, 51, 24)
    round(sw, 14)
    line(sw)
    local dot = frame(sw, "Thumb", 4, 4, 16, 16, W)
    round(dot, 9)
    table.insert(refreshers, function()
        sw.BackgroundColor3 = opt[key] and W or B
        dot.BackgroundColor3 = opt[key] and B or W
        dot.Position = px(opt[key] and 31 or 4, 4)
    end)
end
local function step(i, s, key, lo, hi, inc, unit, zero)
    local f = row(i, s)
    local function modify(dir)
        change(key, math.clamp(opt[key] + inc * dir, lo, hi))
    end
    button(f, "−", 174, 2, 44, 44, function()
        modify(-1)
    end).TextSize = 21
    local v = label(f, "", 217, 2, 63, 44, 13)
    v.Font = Enum.Font.Code
    button(f, "+", 280, 2, 44, 44, function()
        modify(1)
    end).TextSize = 21
    table.insert(refreshers, function()
        v.Text = opt[key] == 0 and zero or tostring(opt[key]) .. unit
    end)
end
local function cycle(i, s, key, values)
    local f = row(i, s)
    local b = button(f, "", 181, 5, 135, 38, function()
        change(key, opt[key] % #values + 1)
    end)
    b.Name = key
    line(b)
    table.insert(refreshers, function()
        b.Text = values[opt[key]] .. "   ›"
    end)
end
local function action(i, s, f)
    local obj = button(pages[i], s, 7, heights[i] + 3, 317, 41, f)
    line(obj)
    heights[i] += 49
    pages[i].CanvasSize = px(0, heights[i] + 1)
end
toggle(1, "Aimbot", "aim")
toggle(1, "Silent Aim", "silent")
toggle(1, "Mostrar círculo", "ring")
step(1, "Radio de mira", "radius", 5, 100, 5, "%")
step(1, "Predicción", "lead", 0, 300, 10, " ms", "Off")
step(1, "Respuesta de cámara", "smooth", 5, 60, 5, "")
toggle(1, "Punto de predicción", "leadDot")
toggle(2, "Auto Bounty", "hunt")
toggle(2, "Ataque en caza", "autoHit")
cycle(2, "Combo de teclas", "combo", chains)
step(2, "Pausa por vida", "limit", 0, 80, 5, "%", "Off")
step(2, "Distancia al seguir", "follow", 3, 15, 1, "")
step(2, "Tiempo por rival", "maxTime", 5, 90, 5, " s")
step(2, "Diferencia de nivel", "gap", 0, 1000, 50, "", "Libre")
action(2, "Reiniciar balance de sesión", function()
    table.clear(counters)
    notice("Balance reiniciado")
end)
cycle(3, "Prioridad", "priority", order)
toggle(3, "Mantener objetivo", "retain")
toggle(3, "Evitar obstáculos", "los")
toggle(3, "ESP de jugadores", "radar")
step(3, "Alcance máximo", "cap", 50, 1500, 50, "")
action(3, "Excluir al rival actual", ignore)
action(3, "Borrar exclusiones", function()
    table.clear(ignored)
    table.clear(skipped)
    notice("Lista vacía")
end)
local footer = frame(panel, "Footer", 0, 0, 352, 86)
footer.Position = UDim2.new(0, 0, 1, -87)
round(footer, 15)
frame(footer, "Divider", 15, 1, 322, 1, W)
local status = label(footer, "En espera", 15, 4, 322, 28, 13, true)
local details = label(footer, "", 15, 25, 322, 19, 12, true)
details.Font = Enum.Font.Code
button(footer, "Siguiente", 12, 47, 156, 34, skip)
button(footer, "PARAR", 175, 47, 165, 34, stop, true)
redraw = function()
    for _, f in ipairs(refreshers) do
        f()
    end
end
page(1)
redraw()
local drag
local function place(box, x, y)
    local area = ui.AbsoluteSize
    local scale = box:FindFirstChildOfClass("UIScale")
    local size = box.Size
    local m = scale and scale.Scale or 1
    box.Position = px(
        math.clamp(x, 3, math.max(3, area.X - size.X.Offset * m - 3)),
        math.clamp(y, 3, math.max(3, area.Y - size.Y.Offset * m - 3))
    )
end
local scale = make("UIScale", panel, { Scale = 1 })
local smallScale = make("UIScale", quick, { Scale = 1 })
local function resize()
    local size = ui.AbsoluteSize
    if size.X < 10 or size.Y < 10 then
        return
    end
    local rows = math.clamp(math.floor(((size.Y - 12) / 0.94 - 188) / 49), 3, 7)
    local height = 188 + 49 * rows
    scale.Scale = math.min(1, (size.X - 10) / 352, (size.Y - 12) / height)
    smallScale.Scale = math.min(1, (size.X - 10) / 261, (size.Y - 10) / 76)
    panel.Size = px(352, height)
    for _, box in ipairs({ panel, quick }) do
        place(box, box.Position.X.Offset, box.Position.Y.Offset)
    end
end
listen(ui:GetPropertyChangedSignal("AbsoluteSize"), resize)
resize()
local function draggable(handle, box)
    handle.InputBegan:Connect(function(input)
        if
            input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch
        then
            drag = { input = input, box = box, pos = box.Position, start = input.Position }
        end
    end)
end
draggable(header, panel)
draggable(quickText, quick)
listen(Input.InputChanged, function(input)
    if
        drag
        and (
            drag.input == input
            or (
                input.UserInputType == Enum.UserInputType.MouseMovement
                and drag.input.UserInputType == Enum.UserInputType.MouseButton1
            )
        )
    then
        local dx = input.Position - drag.start
        place(drag.box, drag.pos.X.Offset + dx.X, drag.pos.Y.Offset + dx.Y)
    end
end)
listen(Input.InputEnded, function(input)
    if drag and input == drag.input then
        drag = nil
    end
end)
listen(Input.InputBegan, function(input, used)
    if used or Input:GetFocusedTextBox() then
        return
    end
    local k = input.KeyCode
    if k == Enum.KeyCode.RightControl then
        minimize()
    elseif k == Enum.KeyCode.P then
        stop()
    elseif k == Enum.KeyCode.T then
        skip()
    elseif k == Enum.KeyCode.Y then
        change("aim", not opt.aim)
    end
end)

-- Selección exclusivamente sobre la lista de Players.
local tags = {}
local function clearTags(keep)
    for id, tag in pairs(tags) do
        if not keep or not keep[id] then
            tag:Destroy()
            tags[id] = nil
        end
    end
end
resetHUD = function()
    point.Visible, circle.Visible = false, false
    clearTags()
    message, untilTime = "", 0
    status.Text, details.Text, quickText.Text = "En espera", "", "Snowaa"
end
local function tagRow(row, chosen)
    local id = row.p.UserId
    local tag = tags[id]
    if not tag then
        tag = label(overlay, "", 0, 0, 158, 22, 12)
        tag.Name = "Rival"
        tag.AnchorPoint = Vector2.new(0.5, 1)
        tag.BackgroundTransparency = 0
        tag.Font = Enum.Font.GothamBold
        round(tag, 6)
        tags[id] = tag
    end
    inverse(tag, chosen)
    tag.Position = px(row.xy.X, row.xy.Y - 26)
    tag.Text = string.format(
        "%s  %d%%  ·  %d",
        row.p.Name:sub(1, 11),
        math.ceil(row.hp * 100),
        math.round(row.dist)
    )
end
local function scan(ch, r, cam, now)
    local best, retained
    local seen = {}
    local myLevel = stat(me, "Data", "Level")
    local myTeam = team(me)
    local rad = radius(cam)
    local center = cam.ViewportSize * 0.5
    local rows = {}
    if opt.hunt and target and now - since >= opt.maxTime then
        skipped[target.p.UserId] = now + 8
    end
    for _, p in ipairs(getPlayers()) do
        if p == me or ignored[p.UserId] or (skipped[p.UserId] or 0) > now then
            continue
        end
        if myTeam == "Marines" and team(p) == myTeam then
            continue
        end
        local other, h, root = partData(p)
        if not other or safe(p, other) then
            continue
        end
        local dist = (root.Position - r.Position).Magnitude
        if dist > opt.cap then
            continue
        end
        if opt.gap > 0 then
            local lvl = stat(p, "Data", "Level")
            if not myLevel or not lvl or math.abs(lvl - myLevel) > opt.gap then
                continue
            end
        end
        local xy, visible = project(cam, root.Position)
        local offset = (xy - center).Magnitude
        local same = target and target.ch == other and opt.retain
        if opt.los and not clearPath(ch, other, r.Position, root.Position) then
            continue
        end
        if visible and opt.los and not clearPath(ch, other, cam.CFrame.Position, root.Position) then
            visible = false
        end
        local row = {
            p = p,
            ch = other,
            h = h,
            r = root,
            dist = dist,
            hp = hp(h),
            bounty = bounty(p),
            xy = xy,
            offset = visible and offset or 1e6 + dist,
            visible = visible,
        }
        if opt.radar and visible then
            table.insert(rows, row)
        end
        if not opt.hunt and not (visible and (offset <= rad or same)) then
            continue
        end
        if same then
            retained = row
        end
        if earlier(row, best) then
            best = row
        end
    end
    selectRow(retained or best, now)
    for _, row in ipairs(rows) do
        seen[row.p.UserId] = true
        tagRow(row, target == row)
    end
    clearTags(seen)
end
local function balance()
    local value = bounty(me)
    if not value then
        return "Bounty n/d"
    end
    local faction = team(me)
    counters[faction] = counters[faction] or value
    return string.format("%s %+d", faction == "Marines" and "Honor" or "Bounty", value - counters[faction])
end
local function info(main, extra, now)
    status.Text = main
    details.Text = now < untilTime and message or extra
    local noMouse = extra:find("Sin MousePos") or extra:find("falta MousePos")
    quickText.Text = now < untilTime and message or (noMouse and "Silent · falta MousePos" or main)
end
local function tracking()
    return opt.aim or opt.silent or opt.hunt or opt.radar or opt.leadDot
end
local nextScan, nextText = 0, 0
local function suspend(reason, now)
    selectRow(nil, now)
    clearTags()
    point.Visible = false
    info(reason, balance(), now)
    nextScan = 0
end
local function update(dt)
    if disposed then
        return
    end
    if not ui.Parent then
        clean()
        return
    end
    local cam = workspace.CurrentCamera
    local now = os.clock()
    if (pressed or activeTool) and now >= releaseAt then
        release()
    end
    if not cam then
        suspend("Esperando cámara", now)
        return
    end
    circle.Visible = opt.ring
    if opt.ring then
        local width = radius(cam) * 2
        circle.Size = px(width, width)
    end
    if not tracking() then
        if now >= nextText or target then
            suspend("En espera", now)
            nextText = now + 0.15
        end
        return
    end
    if Input:GetFocusedTextBox() or Gui.MenuIsOpen then
        suspend("En pausa", now)
        return
    end
    local ch, h, r = partData(me)
    if not ch then
        suspend("Esperando personaje", now)
        return
    end
    if opt.hunt then
        local block = localBlock(ch)
        if block then
            suspend(block, now)
            return
        end
        if opt.autoHit and not ch:FindFirstChildOfClass("Tool") then
            suspend("Equipa una herramienta", now)
            return
        end
        if opt.limit == 0 then
            frozen = false
        elseif hp(h) * 100 <= opt.limit then
            frozen = true
        elseif hp(h) * 100 >= opt.limit + 10 then
            frozen = false
        end
        if frozen then
            suspend("Pausa por vida baja", now)
            return
        end
        if h.Sit then
            suspend("Pausa en asiento", now)
            return
        end
    end
    local tool = ch:FindFirstChildOfClass("Tool")
    local mp = opt.silent and mouseValue(tool)
    if opt.hunt and opt.silent and not mp then
        suspend("Caza en pausa · sin MousePos", now)
        return
    end
    if now >= nextScan then
        scan(ch, r, cam, now)
        nextScan = now + 0.085
    end
    if
        not target
        or target.p.Character ~= target.ch
        or not target.r.Parent
        or target.h.Health <= 0
        or not target.ch.Parent
        or safe(target.p, target.ch)
    then
        if target then
            selectRow(nil, now)
            nextScan = 0
        end
        point.Visible = false
        if now >= nextText then
            info(
                opt.hunt and "Caza · buscando rival" or "Buscando dentro del círculo",
                opt.silent and not mp and "Silent · falta MousePos" or balance(),
                now
            )
            nextText = now + 0.12
        end
        return
    end
    local pos = predict(target.r)
    local cf = cam.CFrame
    if opt.aim and cam.CameraType ~= Enum.CameraType.Scriptable and (cf.Position - pos).Magnitude > 0.01 then
        cam.CFrame = cf:Lerp(CFrame.lookAt(cf.Position, pos), 1 - math.exp(-opt.smooth * dt))
    end
    if mp then
        writePoint(mp, pos)
    else
        restore()
    end
    point.Visible = false
    if opt.leadDot then
        local v, on = project(cam, pos)
        point.Visible = on
        if on then
            point.Position = px(v.X, v.Y)
        end
    end
    if opt.hunt then
        attackText = chase(h, r, tool, target, now)
    end
    if now >= nextText then
        local mode = opt.hunt and attackText or (opt.aim and "Cámara" or "Rastreo")
        if opt.silent then
            if not mp then
                mode = "Sin MousePos"
            elseif not opt.hunt then
                mode = "MousePos local"
            end
        end
        local summary = string.format(
            "%s  ·  %d%%  ·  %d studs",
            target.p.Name,
            math.ceil(hp(target.h) * 100),
            math.round(target.dist)
        )
        info(summary, mode .. "  /  " .. balance(), now)
        nextText = now + 0.1
    end
end
listen(me.CharacterRemoving, function()
    stop()
    notice("Pausa por reaparición")
end)
listen(Input.WindowFocusReleased, function()
    if opt.hunt then
        stop()
        notice("Caza detenida")
    end
end)
listen(Players.PlayerRemoving, function(p)
    skipped[p.UserId] = nil
    if target and target.p == p then
        selectRow(nil, os.clock())
    end
end)
Run:BindToRenderStep(name, Enum.RenderPriority.Camera.Value + 1, function(dt)
    local ok, err = pcall(update, dt)
    if not ok then
        Run:UnbindFromRenderStep(name)
        stop()
        clearTags()
        circle.Visible, point.Visible = false, false
        status.Text = "Pausa por error"
        details.Text = tostring(err)
        warn("Snowaa", err)
    end
end)
