local API = AlertaSubastaAPI
local uiFrame

local DEFAULT_WIDTH = 460
local MIN_WIDTH = 360
local MAX_WIDTH = 760
local MIN_HEIGHT = 250
local MAX_HEIGHT = 720
local SIDE_PAD = 14
local TAB_GAP = 6
local SECTION_GAP = 14
local CONTENT_TOP_Y = -74

local activeTab = "ventas"
local ajustandoLayout = false

StaticPopupDialogs["ALERTASUBASTA_CLEAR_CACHE"] = {
    text =
    "¿Seguro que quieres borrar el caché personal de AlertaSubasta?\n(Esto no borra los registros del módulo Logger ni los IDs de objetos).",
    button1 = "Sí, limpiar",
    button2 = "Cancelar",
    OnAccept = function()
        API:ClearCache()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function FormatearTamano(kb)
    kb = kb or 0
    if kb >= 1024 then
        return string.format("%.2f MB", kb / 1024)
    end
    return string.format("%.1f KB", kb)
end

local function AplicarEstiloPlano(f, bgAlpha, borderR, borderG, borderB)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8x8",
            edgeFile = "Interface\\Buttons\\WHITE8x8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        f:SetBackdropColor(0.06, 0.08, 0.11, bgAlpha or 0.94)
        f:SetBackdropBorderColor(borderR or 0.25, borderG or 0.40, borderB or 0.55, 1)
    end
end

local function ObtenerAnchoContenido()
    local frameW = (uiFrame and uiFrame:GetWidth()) or DEFAULT_WIDTH
    return math.max(MIN_WIDTH - (SIDE_PAD * 2), math.floor(frameW) - (SIDE_PAD * 2))
end

-- Ancla cada sección al borde inferior de la sección anterior dentro de su panel
local function CrearSeccion(parent, titulo, anchorBody, contentW)
    local header = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    if anchorBody then
        header:SetPoint("TOPLEFT", anchorBody, "BOTTOMLEFT", 0, -SECTION_GAP)
    else
        header:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    end
    header:SetText("|cff7cc4fa" .. titulo .. "|r")

    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.25, 0.40, 0.55, 0.5)
    line:SetSize(contentW, 1)
    line:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -3)

    local body = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    body:SetPoint("TOPLEFT", line, "BOTTOMLEFT", 0, -5)
    body:SetWidth(contentW)
    body:SetJustifyH("LEFT")
    body:SetSpacing(3)

    return { header = header, line = line, body = body }
end

local function CrearBotonTab(parent, texto, tabId, onClick)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local btn = CreateFrame("Button", nil, parent, template)
    btn:SetHeight(24)
    AplicarEstiloPlano(btn, 0.85, 0.22, 0.34, 0.48)

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("CENTER")
    label:SetText(texto)
    btn.label = label
    btn.tabId = tabId

    btn:SetScript("OnClick", function()
        onClick(tabId)
    end)

    return btn
end

local function ActualizarEstiloTabs()
    if not uiFrame or not uiFrame.tabButtons then return end
    for _, btn in ipairs(uiFrame.tabButtons) do
        local activo = (btn.tabId == activeTab)
        if btn.SetBackdropColor then
            if activo then
                btn:SetBackdropColor(0.16, 0.26, 0.38, 1)
                btn:SetBackdropBorderColor(0.45, 0.72, 0.96, 1)
            else
                btn:SetBackdropColor(0.08, 0.10, 0.14, 0.85)
                btn:SetBackdropBorderColor(0.22, 0.30, 0.40, 0.8)
            end
        end
        if activo then
            btn.label:SetTextColor(1, 1, 1)
        else
            btn.label:SetTextColor(0.65, 0.72, 0.80)
        end
    end
end

local function ActualizarBarraCache(contentW)
    if not uiFrame or not uiFrame.cacheBarBg or not uiFrame.cacheBarFill then return end
    uiFrame.cacheBarBg:SetWidth(contentW)
    local pct = uiFrame.cachePct or 0
    local barW = math.max(2, math.floor(contentW * pct))
    uiFrame.cacheBarFill:SetWidth(barW)
end

-- Ajusta dinámicamente pestañas, líneas divisoras y textos cuando se redimensiona la ventana
local function ActualizarAnchoContenido(frameW)
    if not uiFrame then return end
    local contentW = math.max(MIN_WIDTH - (SIDE_PAD * 2), math.floor(frameW or uiFrame:GetWidth()) - (SIDE_PAD * 2))

    if uiFrame.tabButtons and #uiFrame.tabButtons > 0 then
        local count = #uiFrame.tabButtons
        local tabW = math.floor((contentW - (TAB_GAP * (count - 1))) / count)
        for i, btn in ipairs(uiFrame.tabButtons) do
            btn:ClearAllPoints()
            btn:SetSize(tabW, 24)
            btn:SetPoint("TOPLEFT", uiFrame, "TOPLEFT", SIDE_PAD + (i - 1) * (tabW + TAB_GAP), -38)
        end
    end

    if uiFrame.allSections then
        for i = 1, #uiFrame.allSections do
            local sec = uiFrame.allSections[i]
            sec.line:SetWidth(contentW)
            sec.body:SetWidth(contentW)
        end
    end

    if uiFrame.cacheActionDesc then
        uiFrame.cacheActionDesc:SetWidth(contentW)
    end
    if uiFrame.cacheHintText then
        uiFrame.cacheHintText:SetWidth(contentW)
    end
    ActualizarBarraCache(contentW)
end

local function RecalcularAlturaVentana()
    if not uiFrame or not uiFrame.panels then return end
    local panel = uiFrame.panels[activeTab]
    if not panel then return end

    local total = 74 -- Título + barra de pestañas
    if activeTab == "cache" then
        local usageH = math.max(14, uiFrame.cacheUsageText:GetStringHeight() or 14)
        local descH = math.max(26, uiFrame.cacheActionDesc:GetStringHeight() or 26)
        local hintH = math.max(12, uiFrame.cacheHintText:GetStringHeight() or 12)
        -- header(14+9) + usage + bar(20) + checkbox(36) + desc(6+descH) + btn(38) + hint(10+hintH)
        total = total + 23 + usageH + 20 + 36 + 6 + descH + 38 + 10 + hintH
    elseif panel.sections then
        for i = 1, #panel.sections do
            local sec = panel.sections[i]
            local headerH = math.max(12, sec.header:GetStringHeight() or 12)
            local bodyH = math.max(14, sec.body:GetStringHeight() or 14)
            total = total + headerH + 9 + bodyH
            if i < #panel.sections then
                total = total + SECTION_GAP
            end
        end
    end

    total = total + 38 -- Margen inferior + pie discreto
    local targetH = math.min(MAX_HEIGHT, math.max(MIN_HEIGHT, uiFrame.minUserHeight or 0, math.ceil(total)))

    ajustandoLayout = true
    uiFrame:SetHeight(targetH)
    ajustandoLayout = false
end

local function SeleccionarTab(tabId)
    activeTab = tabId
    if not uiFrame or not uiFrame.panels then return end
    for id, panel in pairs(uiFrame.panels) do
        if id == activeTab then
            panel:Show()
        else
            panel:Hide()
        end
    end
    ActualizarEstiloTabs()
    API:RefreshUI()
end

local function FormatearComprador(buyer)
    if not buyer or buyer == "" then
        return "|cff888888Por confirmar|r"
    elseif buyer == "Mercado" or buyer == "Desconocido" then
        return "|cffaaaaaa" .. buyer .. "|r"
    end
    return "|cff66ccff" .. buyer .. "|r"
end

function API:RefreshUI()
    if not uiFrame then return end
    local db = API:GetDB()
    if not db then return end

    -- Pie discreto: Usuario vs Contribuyente / Developer
    if API.GetLoggerStats then
        uiFrame.roleFooter:SetText("|cff66ccffContribuyente / Developer|r")
    else
        uiFrame.roleFooter:SetText("|cff777777Usuario|r")
    end

    -- =====================================================
    -- PESTAÑA 1: VENTAS (Notificaciones claras, sin datos técnicos)
    -- =====================================================
    uiFrame.ventasResumen:SetText(string.format(
        "Oro ganado: %s   |   Ventas totales: |cffffffff%d|r",
        API.FormatMoney(db.totals.gold),
        db.totals.sales
    ))

    local recientes = db.recent or {}
    local lineasRec = {}
    local maxRec = math.min(8, #recientes)
    for i = 1, maxRec do
        local r = recientes[i]
        local nombre = r.itemName or "Objeto"
        if r.source == "MAIL" and (r.net or 0) > 0 then
            table.insert(lineasRec, string.format(
                "|cffffffff%s|r x%d  ->  %s  |  %s",
                nombre, r.qty or 1, API.FormatMoney(r.net), FormatearComprador(r.buyer)
            ))
        else
            table.insert(lineasRec, string.format(
                "|cffffffff%s|r  |cffaaaaaa(Por cobrar en buzón)|r",
                nombre
            ))
        end
    end
    if #recientes > maxRec then
        table.insert(lineasRec, string.format("|cff888888... y %d ventas más en el buzón.|r", #recientes - maxRec))
    end
    uiFrame.ventasRecientes:SetText(
        #lineasRec > 0 and table.concat(lineasRec, "\n")
        or "|cff888888Sin ventas pendientes. Se limpia al abrir tus correos o pulsar Abrir todo.|r"
    )

    local cobros = API.GetRecentCollected and API:GetRecentCollected() or {}
    local lineasCobros = {}
    for i = 1, math.min(6, #cobros) do
        local c = cobros[i]
        table.insert(lineasCobros, string.format(
            "|cffffffff%s|r x%d  ->  %s  |  %s",
            c.itemName or "Objeto",
            c.qty or 1,
            API.FormatMoney(c.net or 0),
            FormatearComprador(c.buyer)
        ))
    end
    uiFrame.ventasCobros:SetText(
        #lineasCobros > 0 and table.concat(lineasCobros, "\n")
        or "|cff888888Aún no has cobrado ventas en esta sesión.|r"
    )

    -- =====================================================
    -- PESTAÑA 2: ESTADÍSTICAS (Top oro, Más vendido, Comprador + artículo, 5 días)
    -- =====================================================
    local items = {}
    local masVendido = nil
    for nombre, data in pairs(db.items) do
        local entry = {
            nombre = nombre,
            gold = data.gold or 0,
            qty = data.qty or 0,
            sales = data.sales or 0,
        }
        table.insert(items, entry)
        if not masVendido
            or entry.qty > masVendido.qty
            or (entry.qty == masVendido.qty and entry.sales > masVendido.sales)
            or (entry.qty == masVendido.qty and entry.sales == masVendido.sales and entry.gold > masVendido.gold) then
            masVendido = entry
        end
    end
    table.sort(items, function(a, b) return a.gold > b.gold end)

    local lineasItems = {}
    for i = 1, math.min(5, #items) do
        local it = items[i]
        table.insert(lineasItems, string.format(
            "%d. %s (x%d) -> %s",
            i, it.nombre, it.qty, API.FormatMoney(it.gold)
        ))
    end
    if masVendido then
        table.insert(lineasItems, string.format(
            "|cff7cc4faMás vendido (unidades):|r |cffffffff%s|r (x%d en %d %s)",
            masVendido.nombre,
            masVendido.qty,
            masVendido.sales,
            masVendido.sales == 1 and "venta" or "ventas"
        ))
    end
    uiFrame.statsItems:SetText(
        #lineasItems > 0 and table.concat(lineasItems, "\n")
        or "|cff888888Sin ventas registradas todavía.|r"
    )

    local compradores = {}
    for buyer, data in pairs(db.buyers) do
        if data and (data.count or 0) > 0 then
            local topItem, _, topQty = API:GetBuyerTopItem(data)
            table.insert(compradores, {
                buyer = buyer,
                count = data.count or 0,
                gold = data.gold or 0,
                topItem = topItem,
                topQty = topQty or 0,
            })
        end
    end
    table.sort(compradores, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.gold > b.gold
    end)

    local star = API.StarIcon or "*"
    local lineasComp = {}
    for i = 1, math.min(5, #compradores) do
        local c = compradores[i]
        local prefijo = (c.count > 2 or i == 1) and (star .. " ") or (i .. ". ")
        local linea = string.format(
            "%s|cff66ccff%s|r (%d %s) -> %s",
            prefijo,
            c.buyer,
            c.count,
            c.count == 1 and "compra" or "compras",
            API.FormatMoney(c.gold)
        )
        if c.topItem then
            linea = linea .. string.format(
                "\n    |cffaaaaaaArt. más comprado:|r |cffffffff%s|r (x%d)",
                c.topItem, c.topQty
            )
        else
            linea = linea .. "\n    |cff888888Art. más comprado: (se registrará en próximas ventas)|r"
        end
        table.insert(lineasComp, linea)
    end
    uiFrame.statsBuyers:SetText(
        #lineasComp > 0 and table.concat(lineasComp, "\n")
        or "|cff888888Sin compradores identificados todavía.|r"
    )

    local dias = {}
    for fecha, data in pairs(db.daily) do
        table.insert(dias, { fecha = fecha, gold = data.gold or 0, sales = data.sales or 0 })
    end
    table.sort(dias, function(a, b) return a.fecha > b.fecha end)

    local lineasDias = {}
    for i = 1, math.min(5, #dias) do
        local d = dias[i]
        table.insert(lineasDias, string.format(
            "%s  (%d vtas)  ->  %s",
            d.fecha, d.sales, API.FormatMoney(d.gold)
        ))
    end
    uiFrame.statsDaily:SetText(
        #lineasDias > 0 and table.concat(lineasDias, "\n")
        or "|cff888888Sin ganancias diarias registradas aún.|r"
    )

    -- =====================================================
    -- PESTAÑA 3: CACHÉ (Límite 1 MB, autolimpieza y limpieza manual)
    -- =====================================================
    local kb = API:GetCacheSizeBytes() / 1024
    local maxKB = db.config.maxCacheKB or 1024
    local pct = math.min(1, math.max(0, kb / math.max(1, maxKB)))
    uiFrame.cachePct = pct
    local colorPeso = (pct >= 0.85) and "|cffff5555" or "|cff66ccff"

    local textoCache = string.format(
        "Caché personal: %s%s|r / %s (%.1f%%)",
        colorPeso, FormatearTamano(kb), FormatearTamano(maxKB), pct * 100
    )
    if API.GetLoggerStats then
        local count, logKB, logMax = API:GetLoggerStats()
        textoCache = textoCache .. string.format(
            "\nMódulo Logger: |cffffffff%d|r registros (%s / %s)",
            count, FormatearTamano(logKB), FormatearTamano(logMax)
        )
    end
    uiFrame.cacheUsageText:SetText(textoCache)

    ActualizarBarraCache(ObtenerAnchoContenido())
    if pct >= 0.85 then
        uiFrame.cacheBarFill:SetColorTexture(0.90, 0.30, 0.30, 0.9)
    else
        uiFrame.cacheBarFill:SetColorTexture(0.28, 0.62, 0.92, 0.9)
    end

    local autoClear = db.config.autoClearOnLimit and true or false
    uiFrame.autoClearCheck:SetChecked(autoClear)
    if autoClear then
        uiFrame.cacheActionDesc:SetText(string.format(
            "Acción al llegar a %s: |cff55ff55Autolimpiar caché automáticamente|r.\n(Los IDs de objetos aprendidos se conservan).",
            FormatearTamano(maxKB)
        ))
    else
        uiFrame.cacheActionDesc:SetText(string.format(
            "Acción al llegar a %s: |cffffd100Solo avisar en el chat|r sin borrar datos.\nPuedes limpiar el caché cuando gustes con el botón inferior.",
            FormatearTamano(maxKB)
        ))
    end

    RecalcularAlturaVentana()
end

function API:InitUI()
    if uiFrame then return end

    local db = API:GetDB()
    local savedW = db and db.config and tonumber(db.config.uiWidth) or DEFAULT_WIDTH
    local initW = math.min(MAX_WIDTH, math.max(MIN_WIDTH, savedW))
    local initContentW = initW - (SIDE_PAD * 2)

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    uiFrame = CreateFrame("Frame", "AlertaSubastaFrame", UIParent, template)
    uiFrame:SetSize(initW, 320)
    uiFrame:SetPoint("CENTER")
    uiFrame:SetFrameStrata("DIALOG")
    uiFrame:SetMovable(true)
    uiFrame:SetResizable(true)
    uiFrame:SetClampedToScreen(true)
    uiFrame:EnableMouse(true)
    uiFrame:RegisterForDrag("LeftButton")
    uiFrame:SetScript("OnDragStart", uiFrame.StartMoving)
    uiFrame:SetScript("OnDragStop", uiFrame.StopMovingOrSizing)
    uiFrame:Hide()

    if uiFrame.SetResizeBounds then
        uiFrame:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
    elseif uiFrame.SetMinResize then
        uiFrame:SetMinResize(MIN_WIDTH, MIN_HEIGHT)
        uiFrame:SetMaxResize(MAX_WIDTH, MAX_HEIGHT)
    end

    AplicarEstiloPlano(uiFrame, 0.94, 0.30, 0.50, 0.70)
    table.insert(UISpecialFrames, "AlertaSubastaFrame")

    local titulo = uiFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titulo:SetPoint("TOPLEFT", uiFrame, "TOPLEFT", SIDE_PAD, -12)
    titulo:SetText("|cffffffffAlertaSubasta|r")

    local closeBtn = CreateFrame("Button", nil, uiFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", uiFrame, "TOPRIGHT", -4, -4)

    -- Barra de 3 pestañas
    uiFrame.tabButtons = {
        CrearBotonTab(uiFrame, "Ventas", "ventas", SeleccionarTab),
        CrearBotonTab(uiFrame, "Estadísticas", "stats", SeleccionarTab),
        CrearBotonTab(uiFrame, "Caché", "cache", SeleccionarTab),
    }

    -- Panel 1: Ventas
    local pVentas = CreateFrame("Frame", nil, uiFrame)
    pVentas:SetPoint("TOPLEFT", uiFrame, "TOPLEFT", SIDE_PAD, CONTENT_TOP_Y)
    pVentas:SetPoint("BOTTOMRIGHT", uiFrame, "BOTTOMRIGHT", -SIDE_PAD, 30)

    local sVResumen         = CrearSeccion(pVentas, "RESUMEN", nil, initContentW)
    local sVRecientes       = CrearSeccion(pVentas, "NOTIFICACIONES DE VENTAS", sVResumen.body, initContentW)
    local sVCobros          = CrearSeccion(pVentas, "ÚLTIMOS COBROS (SESIÓN)", sVRecientes.body, initContentW)
    pVentas.sections        = { sVResumen, sVRecientes, sVCobros }

    uiFrame.ventasResumen   = sVResumen.body
    uiFrame.ventasRecientes = sVRecientes.body
    uiFrame.ventasCobros    = sVCobros.body

    -- Panel 2: Estadísticas
    local pStats            = CreateFrame("Frame", nil, uiFrame)
    pStats:SetPoint("TOPLEFT", uiFrame, "TOPLEFT", SIDE_PAD, CONTENT_TOP_Y)
    pStats:SetPoint("BOTTOMRIGHT", uiFrame, "BOTTOMRIGHT", -SIDE_PAD, 30)
    pStats:Hide()

    local sSItems       = CrearSeccion(pStats, "ARTÍCULOS QUE MÁS ORO GENERARON", nil, initContentW)
    local sSBuyers      = CrearSeccion(pStats, "COMPRADOR MÁS FRECUENTE Y ARTÍCULO", sSItems.body, initContentW)
    local sSDaily       = CrearSeccion(pStats, "GANANCIAS POR DÍA (ÚLTIMOS 5)", sSBuyers.body, initContentW)
    pStats.sections     = { sSItems, sSBuyers, sSDaily }

    uiFrame.statsItems  = sSItems.body
    uiFrame.statsBuyers = sSBuyers.body
    uiFrame.statsDaily  = sSDaily.body

    -- Panel 3: Caché
    local pCache        = CreateFrame("Frame", nil, uiFrame)
    pCache:SetPoint("TOPLEFT", uiFrame, "TOPLEFT", SIDE_PAD, CONTENT_TOP_Y)
    pCache:SetPoint("BOTTOMRIGHT", uiFrame, "BOTTOMRIGHT", -SIDE_PAD, 30)
    pCache:Hide()

    local sCUsage = CrearSeccion(pCache, "ALMACENAMIENTO DEL CACHÉ", nil, initContentW)
    uiFrame.cacheUsageText = sCUsage.body

    local barBg = pCache:CreateTexture(nil, "BACKGROUND")
    barBg:SetColorTexture(0.14, 0.18, 0.24, 1)
    barBg:SetSize(initContentW, 10)
    barBg:SetPoint("TOPLEFT", sCUsage.body, "BOTTOMLEFT", 0, -10)
    uiFrame.cacheBarBg = barBg

    local barFill = pCache:CreateTexture(nil, "ARTWORK")
    barFill:SetColorTexture(0.28, 0.62, 0.92, 0.9)
    barFill:SetSize(2, 10)
    barFill:SetPoint("TOPLEFT", barBg, "TOPLEFT", 0, 0)
    uiFrame.cacheBarFill = barFill

    local cb = CreateFrame("CheckButton", nil, pCache, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", barBg, "BOTTOMLEFT", -2, -12)
    cb:SetScript("OnClick", function(self)
        API:SetAutoClearOnLimit(self:GetChecked())
    end)
    uiFrame.autoClearCheck = cb

    local cbLabel = pCache:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cbLabel:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    cbLabel:SetText("Autolimpiar caché al llegar al límite")

    local actionDesc = pCache:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    actionDesc:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 2, -6)
    actionDesc:SetWidth(initContentW)
    actionDesc:SetJustifyH("LEFT")
    actionDesc:SetSpacing(3)
    uiFrame.cacheActionDesc = actionDesc

    local clearBtn = CreateFrame("Button", nil, pCache, "UIPanelButtonTemplate")
    clearBtn:SetSize(150, 24)
    clearBtn:SetPoint("TOPLEFT", actionDesc, "BOTTOMLEFT", 0, -14)
    clearBtn:SetText("Limpiar caché ahora")
    clearBtn:SetScript("OnClick", function()
        StaticPopup_Show("ALERTASUBASTA_CLEAR_CACHE")
    end)

    local hintText = pCache:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hintText:SetPoint("TOPLEFT", clearBtn, "BOTTOMLEFT", 0, -10)
    hintText:SetWidth(initContentW)
    hintText:SetJustifyH("LEFT")
    hintText:SetText("Comandos: /as limite <KB>  |  /as cooldown <seg>  |  /as limpiar")
    uiFrame.cacheHintText = hintText

    uiFrame.allSections = { sVResumen, sVRecientes, sVCobros, sSItems, sSBuyers, sSDaily, sCUsage }
    uiFrame.panels = {
        ventas = pVentas,
        stats  = pStats,
        cache  = pCache,
    }

    -- Pie discreto: Usuario / Contribuyente / Developer
    uiFrame.roleFooter = uiFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    uiFrame.roleFooter:SetPoint("BOTTOMLEFT", uiFrame, "BOTTOMLEFT", SIDE_PAD, 10)

    -- Esquina arrastrable para redimensionar suavemente (sin saltos al hacer clic)
    local resizeBtn = CreateFrame("Button", nil, uiFrame)
    resizeBtn:SetSize(16, 16)
    resizeBtn:SetPoint("BOTTOMRIGHT", uiFrame, "BOTTOMRIGHT", -3, 3)
    resizeBtn:SetFrameLevel(uiFrame:GetFrameLevel() + 10)
    resizeBtn:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    resizeBtn:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    resizeBtn:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")

    local resizeStartX, resizeStartY, resizeStartW, resizeStartH

    local function FinalizarRedimension()
        resizeBtn:SetScript("OnUpdate", nil)
        if not uiFrame.isSizing then return end
        uiFrame.isSizing = false

        local w = math.floor(uiFrame:GetWidth() + 0.5)
        local h = math.floor(uiFrame:GetHeight() + 0.5)
        local curDB = API:GetDB()
        if curDB and curDB.config then
            curDB.config.uiWidth = w
        end
        if resizeStartH and math.abs(h - resizeStartH) > 4 then
            uiFrame.minUserHeight = (h < resizeStartH) and nil or h
        end
        ActualizarAnchoContenido(w)
        RecalcularAlturaVentana()
    end

    resizeBtn:SetScript("OnMouseDown", function(self, button)
        if button == "RightButton" then
            -- Clic derecho en la esquina restaura tamaño por defecto
            local curDB = API:GetDB()
            if curDB and curDB.config then
                curDB.config.uiWidth = DEFAULT_WIDTH
            end
            uiFrame.minUserHeight = nil
            ajustandoLayout = true
            uiFrame:SetWidth(DEFAULT_WIDTH)
            ajustandoLayout = false
            ActualizarAnchoContenido(DEFAULT_WIDTH)
            RecalcularAlturaVentana()
            return
        end
        if button ~= "LeftButton" then return end

        -- Fija el ancla a TOPLEFT antes de arrastrar para evitar saltos por anclaje CENTER
        local left, top = uiFrame:GetLeft(), uiFrame:GetTop()
        if left and top then
            uiFrame:ClearAllPoints()
            uiFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end

        local scale = uiFrame:GetEffectiveScale()
        local cx, cy = GetCursorPosition()
        resizeStartX = cx / scale
        resizeStartY = cy / scale
        resizeStartW = uiFrame:GetWidth()
        resizeStartH = uiFrame:GetHeight()
        uiFrame.isSizing = true

        self:SetScript("OnUpdate", function()
            if not IsMouseButtonDown("LeftButton") then
                FinalizarRedimension()
                return
            end
            local curScale = uiFrame:GetEffectiveScale()
            local mx, my = GetCursorPosition()
            local dx = (mx / curScale) - resizeStartX
            local dy = resizeStartY - (my / curScale)

            local newW = math.min(MAX_WIDTH, math.max(MIN_WIDTH, math.floor(resizeStartW + dx + 0.5)))
            local newH = math.min(MAX_HEIGHT, math.max(MIN_HEIGHT, math.floor(resizeStartH + dy + 0.5)))

            ajustandoLayout = true
            uiFrame:SetSize(newW, newH)
            ajustandoLayout = false
            ActualizarAnchoContenido(newW)
        end)
    end)

    resizeBtn:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" then
            FinalizarRedimension()
        end
    end)

    uiFrame:SetScript("OnHide", function()
        if uiFrame.isSizing then
            FinalizarRedimension()
        end
    end)

    uiFrame:SetScript("OnSizeChanged", function(self, w)
        if ajustandoLayout then return end
        ActualizarAnchoContenido(w)
    end)

    ActualizarAnchoContenido(initW)
    ActualizarEstiloTabs()

    API:Subscribe("CACHE_UPDATED", function()
        if uiFrame:IsShown() then
            API:RefreshUI()
        end
    end)
end

function API:ToggleUI()
    if not uiFrame then API:InitUI() end
    if uiFrame:IsShown() then
        uiFrame:Hide()
    else
        uiFrame:Show()
        API:RefreshUI()
    end
end
