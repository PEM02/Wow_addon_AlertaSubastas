local ADDON_NAME = ...

-- API pública para módulos montables (ej. AlertaSubasta_Logger) y la UI
AlertaSubastaAPI = AlertaSubastaAPI or {}
local API = AlertaSubastaAPI
local listeners = {}

function API:Subscribe(eventName, callback)
    if not listeners[eventName] then
        listeners[eventName] = {}
    end
    table.insert(listeners[eventName], callback)
end

function API:Emit(eventName, payload)
    local subs = listeners[eventName]
    if not subs then return end
    for i = 1, #subs do
        local ok, err = pcall(subs[i], payload)
        if not ok then
            print("|cffff4444[AlertaSubasta]|r Error en módulo (" .. eventName .. "): " .. tostring(err))
        end
    end
end

-- Compatibilidad de bolsas entre clientes Classic / Forever
local GetBagSlots       = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
local GetBagLink        = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink

-- Constantes de caché
local DEFAULT_MAX_KB    = 1024 -- 1 MB por defecto
local MAX_RECENT_ITEMS  = 50
local MAX_SESSION_ITEMS = 8

-- Estado interno volátil (RAM)
local db
local nameToID          = {}
local procesadosBuzon   = {}
local solicitadosTexto  = {}
local abiertosBuzon     = {}
local abriendoTodo      = false
local ultimoConteoBuzon = 0
local ultimoTotalBuzon  = 0
local colaEnVivo        = {}
local ventasEnCola      = 0
local enCooldownVivo    = false
local ultimosCobros     = {} -- Solo RAM (no ocupa SavedVariables)

-- Acumulador para debounce de 1.5s al cobrar correos ("Abrir todo")
local timerBuzon        = nil
local tandaBuzon        = {
    ventas = 0,
    oroTotal = 0,
    detalle = {},
    compradores = {},
}

-- Patrones seguros para cualquier idioma del cliente
local function EscaparPatron(str)
    if not str then return nil end
    return "^" .. str:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
end

local SOLD_CHAT_PATTERN    = EscaparPatron(ERR_AUCTION_SOLD_S)
local SOLD_MAIL_PATTERN    = EscaparPatron(AUCTION_SOLD_MAIL_SUBJECT)
local WON_MAIL_PATTERN     = EscaparPatron(AUCTION_WON_MAIL_SUBJECT)
local EXPIRED_MAIL_PATTERN = EscaparPatron(AUCTION_EXPIRED_MAIL_SUBJECT)

local function AhoraUnix()
    return (GetServerTime and GetServerTime()) or time()
end

-- En clientes modernos (12.0+ / Forever), eventos como CHAT_MSG_SYSTEM dentro de instancias
-- envían "secret strings" que lanzan error si un addon intenta leerlos o hacer :match()
local function EsAccesible(val)
    if val == nil then return false end
    if issecretvalue and issecretvalue(val) then return false end
    if canaccessvalue and not canaccessvalue(val) then return false end
    return true
end

-- Separa "Cuero ligero (20)" -> "Cuero ligero", 20 (limpiando enlaces/colores si llegan)
local function ExtraerNombreYCantidad(raw)
    if not raw or raw == "" then return nil, nil end
    local clean = raw:gsub("|H.-|h%[(.-)%]|h", "%1")
    clean = clean:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    clean = clean:gsub("^%s+", ""):gsub("%s+$", "")
    local base, cantStr = clean:match("^(.-)%s*%((%d+)%)$")
    if base and base ~= "" and cantStr then
        return base, tonumber(cantStr)
    end
    return clean, nil
end

local function FormatearOro(cobre)
    cobre = math.floor(math.max(0, cobre or 0))
    if GetCoinTextureString then
        return GetCoinTextureString(cobre)
    end
    local g = math.floor(cobre / 10000)
    local s = math.floor((cobre % 10000) / 100)
    local c = cobre % 100
    return string.format("%do %dp %dc", g, s, c)
end
API.FormatMoney = FormatearOro

-- Icono nativo de estrella de WoW (evita el cuadro vacío □)
local STAR_ICON = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:12:12:0:0|t"
API.StarIcon = STAR_ICON

-- Inicialización de SavedVariables
local function InitDB()
    if type(AlertaSubastaDB) ~= "table" then
        AlertaSubastaDB = {}
    end
    db = AlertaSubastaDB

    db.config = db.config or {}
    if db.config.cooldown == nil then db.config.cooldown = 60 end

    -- Migración única del límite viejo (50 KB) al nuevo límite por defecto de 1 MB (1024 KB)
    if (db.config.schemaVersion or 1) < 2 then
        if db.config.maxCacheKB == nil or db.config.maxCacheKB == 50 then
            db.config.maxCacheKB = DEFAULT_MAX_KB
        end
        if db.config.autoClearOnLimit == nil then
            db.config.autoClearOnLimit = true
        end
        db.config.schemaVersion = 2
    end

    if db.config.maxCacheKB == nil then db.config.maxCacheKB = DEFAULT_MAX_KB end
    if db.config.autoClearOnLimit == nil then db.config.autoClearOnLimit = true end

    db.totals                = db.totals or { gold = 0, sales = 0 }
    db.daily                 = db.daily or {}
    db.items                 = db.items or {}
    db.buyers                = db.buyers or {}
    db.recent                = db.recent or {}
    db.itemIds               = db.itemIds or {}

    -- Limpia entradas anónimas viejas para que no aparezcan como comprador frecuente
    db.buyers["Desconocido"] = nil
    db.buyers["Mercado"]     = nil
    db.itemIds[""]           = nil
end

function API:GetDB()
    if not db then InitDB() end
    return db
end

function API:GetRecentCollected()
    return ultimosCobros
end

function API:SetAutoClearOnLimit(enabled)
    if not db then InitDB() end
    db.config.autoClearOnLimit = enabled and true or false
    API:Emit("CACHE_UPDATED", db)
end

-- Devuelve el artículo más comprado por un comprador (nombre, compras, cantidad, oro)
function API:GetBuyerTopItem(buyerData)
    if not buyerData or type(buyerData.items) ~= "table" then
        return nil, 0, 0, 0
    end
    local bestName, bestCount, bestQty, bestGold = nil, 0, 0, 0
    for itemName, info in pairs(buyerData.items) do
        local c = info.count or 0
        local q = info.qty or 0
        local g = info.gold or 0
        if (c > bestCount) or (c == bestCount and g > bestGold) or (c == bestCount and g == bestGold and q > bestQty) then
            bestName = itemName
            bestCount = c
            bestQty = q
            bestGold = g
        end
    end
    return bestName, bestCount, bestQty, bestGold
end

-- Estima peso aproximado en bytes del caché limpiable del Core
function API:GetCacheSizeBytes()
    if not db then InitDB() end
    local bytes = 120
    for k in pairs(db.daily) do
        bytes = bytes + #k + 45
    end
    for k in pairs(db.items) do
        bytes = bytes + #k + 55
    end
    for k, b in pairs(db.buyers) do
        bytes = bytes + #k + 45
        if type(b) == "table" and type(b.items) == "table" then
            for itemK in pairs(b.items) do
                bytes = bytes + #itemK + 40
            end
        end
    end
    for i = 1, #db.recent do
        local r = db.recent[i]
        if r then
            bytes = bytes + #(r.itemName or "") + #(r.buyer or "") + 60
        end
    end
    return bytes
end

function API:ClearCache(silencioso)
    if not db then InitDB() end

    -- Cancela cualquier notificación de tanda en vuelo
    if timerBuzon then
        timerBuzon:Cancel()
        timerBuzon = nil
    end
    tandaBuzon.ventas = 0
    tandaBuzon.oroTotal = 0
    wipe(tandaBuzon.detalle)
    wipe(tandaBuzon.compradores)

    db.totals = { gold = 0, sales = 0 }
    wipe(db.daily)
    wipe(db.items)
    wipe(db.buyers)
    wipe(db.recent)
    wipe(ultimosCobros)
    -- Nota: db.itemIds NO se borra para conservar el diccionario de IDs aprendidos
    if not silencioso then
        print("|cff00ff00[AlertaSubasta]|r Caché personal limpiado.")
    end
    API:Emit("CACHE_UPDATED", db)
end

-- Indexa nombre -> itemID desde todas las bolsas (incluida faltriquera de hierbas/materiales)
local function IndexarBolsas()
    if not GetBagSlots or not GetBagLink then return end
    if not db then InitDB() end
    local maxBag = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, maxBag do
        local slots = GetBagSlots(bag) or 0
        for slot = 1, slots do
            local link = GetBagLink(bag, slot)
            if link then
                local id, name = link:match("Hitem:(%d+).-%[(.-)%]")
                if id and name and name ~= "" then
                    local numId = tonumber(id)
                    nameToID[name] = numId
                    db.itemIds[name] = numId
                end
            end
        end
    end
end

local function ResolverItemID(itemName, fallbackLink)
    if not db then InitDB() end
    if fallbackLink then
        local id = fallbackLink:match("Hitem:(%d+)")
        if id then
            local numId = tonumber(id)
            if itemName then
                nameToID[itemName] = numId
                db.itemIds[itemName] = numId
            end
            return numId
        end
    end
    if itemName and nameToID[itemName] then
        return nameToID[itemName]
    end
    if itemName and db.itemIds and db.itemIds[itemName] then
        return db.itemIds[itemName]
    end
    if itemName and GetItemInfo then
        local _, link = GetItemInfo(itemName)
        if link then
            local id = link:match("Hitem:(%d+)")
            if id then
                local numId = tonumber(id)
                nameToID[itemName] = numId
                db.itemIds[itemName] = numId
                return numId
            end
        end
    end
    return 0
end

local function ConstruirClaveCorreo(index, subject, money, hasItem, daysLeft)
    return string.format(
        "%d|%s|%d|%d|%.6f",
        index, tostring(subject), money or 0, hasItem or 0, daysLeft or 0
    )
end

local function ConstruirClaveReciente(subject, money, daysLeft)
    return string.format("%s|%d|%.4f", tostring(subject), money or 0, daysLeft or 0)
end

-- Elimina una entrada de db.recent cuando el usuario abre o cobra un correo
local function LimpiarRecientePorCorreo(mailKey, itemName)
    if not db or not db.recent or #db.recent == 0 then return end
    local removido = false
    if mailKey then
        for i = #db.recent, 1, -1 do
            if db.recent[i].mailKey == mailKey then
                table.remove(db.recent, i)
                removido = true
            end
        end
    end
    if not removido and itemName then
        for i = 1, #db.recent do
            if db.recent[i].itemName == itemName then
                table.remove(db.recent, i)
                removido = true
                break
            end
        end
    end
    if removido then
        API:Emit("CACHE_UPDATED", db)
    end
end

-- Sincroniza db.recent con los correos de venta aún sin abrir/cobrar del buzón
local function SincronizarRecientesDesdeBuzon()
    if not db then InitDB() end
    if abriendoTodo then return end

    local numItems = GetInboxNumItems() or 0
    local nuevos = {}
    for i = 1, numItems do
        local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
        if subject and money and money > 0 then
            local invoiceType, itemName, playerName, bid, _, deposit, consignment, _, _, _, count, commerceAuction =
                GetInboxInvoiceInfo(i)
            local subjRaw = SOLD_MAIL_PATTERN and subject:match(SOLD_MAIL_PATTERN) or nil

            if invoiceType == "seller" or subjRaw then
                local mailKey = ConstruirClaveReciente(subject, money, daysLeft)
                if not abiertosBuzon[mailKey] then
                    local subjName, subjQty = ExtraerNombreYCantidad(subjRaw)
                    local invName, invQty   = ExtraerNombreYCantidad(itemName)
                    local nombre            = (invName and invName ~= "") and invName or subjName or subject
                    local cantidad          = (count and count > 0 and count)
                        or (invQty and invQty > 0 and invQty)
                        or (subjQty and subjQty > 0 and subjQty)
                        or 1
                    local esAnonimo         = (not playerName or playerName == "")
                    local comprador         = esAnonimo and (commerceAuction and "Mercado" or "Desconocido") or
                        playerName
                    local cut               = consignment or 0
                    local gross             = (bid and bid > 0) and bid or (money + cut - (deposit or 0))
                    local net               = math.max(0, gross - cut)
                    local ageSec            = math.max(0, math.floor((30 - (daysLeft or 30)) * 86400))

                    table.insert(nuevos, {
                        itemName = nombre,
                        qty = cantidad,
                        net = net,
                        buyer = comprador,
                        ts = AhoraUnix() - ageSec,
                        mailKey = mailKey,
                        source = "MAIL",
                    })
                    if #nuevos >= MAX_RECENT_ITEMS then
                        break
                    end
                end
            end
        end
    end

    db.recent = nuevos
    API:Emit("CACHE_UPDATED", db)
end

-- Precarga facturas solo en correos de subasta (no toca correos personales)
local function PrecargarFacturasSubasta()
    local numItems = GetInboxNumItems() or 0
    for i = 1, numItems do
        local _, _, _, subject, money, _, _, hasItem = GetInboxHeaderInfo(i)
        if subject then
            local esVenta = (money and money > 0) and SOLD_MAIL_PATTERN and subject:match(SOLD_MAIL_PATTERN)
            local esCompra = (hasItem and hasItem > 0) and WON_MAIL_PATTERN and subject:match(WON_MAIL_PATTERN)
            if esVenta or esCompra then
                local reqKey = i .. "|" .. subject .. "|" .. (money or 0)
                if not solicitadosTexto[reqKey] and not GetInboxInvoiceInfo(i) then
                    solicitadosTexto[reqKey] = true
                    GetInboxText(i)
                end
            end
        end
    end
end

-- =========================================================
-- 1. ALERTAS EN VIVO (Leading + Throttle configurable 60s)
-- =========================================================
local ultimoAvisoVentaTS = 0
local debugMode = false

local function DebugLog(msg)
    if debugMode then
        print("|cffffcc00[AlertaSubasta Debug]|r " .. tostring(msg))
    end
end

local function ReproducirSonidoVenta()
    local coinSound = (SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND) or 120
    local willPlay = false
    if PlaySound then
        willPlay = PlaySound(coinSound, "Master")
        if not willPlay then
            willPlay = PlaySound(coinSound)
        end
    end
    if not willPlay and PlaySoundFile then
        willPlay = PlaySoundFile(567428, "Master")
    end
    DebugLog("Sonido ID=" .. tostring(coinSound) .. " willPlay=" .. tostring(willPlay))
end

local function DispararAlertaVivo(textoPantalla, textoChat)
    ReproducirSonidoVenta()
    local color = (ChatTypeInfo and ChatTypeInfo["RAID_WARNING"]) or { r = 1, g = 0.82, b = 0 }
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, textoPantalla, color)
    elseif UIErrorsFrame and UIErrorsFrame.AddMessage then
        UIErrorsFrame:AddMessage(textoPantalla, color.r or 1, color.g or 0.82, color.b or 0, 1.0)
    end
    print("|cff00ff00[AlertaSubasta]|r " .. textoChat)
end

local function VaciarColaEnVivo()
    if ventasEnCola == 0 then
        enCooldownVivo = false
        return
    end

    local partes = {}
    for item, cant in pairs(colaEnVivo) do
        table.insert(partes, cant > 1 and (item .. " x" .. cant) or item)
    end

    DispararAlertaVivo(
        string.format("¡%d subastas vendidas!", ventasEnCola),
        "Resumen (" .. ventasEnCola .. "): " .. table.concat(partes, ", ")
    )

    wipe(colaEnVivo)
    ventasEnCola = 0
    C_Timer.After(db.config.cooldown, VaciarColaEnVivo)
end

local function AgregarNotificacionReciente(itemName)
    if not db then InitDB() end
    table.insert(db.recent, 1, {
        itemName = itemName,
        qty = 1,
        net = 0,
        buyer = nil,
        ts = AhoraUnix(),
        source = "LIVE",
    })
    while #db.recent > MAX_RECENT_ITEMS do
        table.remove(db.recent)
    end
    API:Emit("CACHE_UPDATED", db)
end

local function EncolarVentaEnVivo(itemName)
    if not db then InitDB() end
    AgregarNotificacionReciente(itemName)

    local cd = db.config.cooldown or 60
    if cd <= 0 then
        DispararAlertaVivo("¡Subasta vendida!: " .. itemName, "Vendiste: " .. itemName)
        return
    end

    if not enCooldownVivo then
        enCooldownVivo = true
        DispararAlertaVivo("¡Subasta vendida!: " .. itemName, "Vendiste: " .. itemName)
        C_Timer.After(cd, VaciarColaEnVivo)
    else
        colaEnVivo[itemName] = (colaEnVivo[itemName] or 0) + 1
        ventasEnCola = ventasEnCola + 1
    end
end

-- =========================================================
-- 2. INTERCEPCIÓN DE BUZÓN Y NOTIFICACIÓN DE COMPRADORES
-- =========================================================
local function MostrarResumenBuzon()
    timerBuzon = nil
    if tandaBuzon.ventas == 0 then return end

    if tandaBuzon.ventas == 1 then
        local d = tandaBuzon.detalle[1]
        local bInfo = db.buyers[d.buyer]
        local tagFrec = (bInfo and bInfo.count > 2)
            and (" |cffffd100[" .. STAR_ICON .. " Frecuente: " .. bInfo.count .. "x]|r")
            or ""
        local colorComp = (d.buyer == "Mercado" or d.buyer == "Desconocido") and "|cffaaaaaa" or "|cff66ccff"
        print(string.format(
            "|cff00ff00[AlertaSubasta]|r Cobrado: %s x%d -> %s | Comprador: %s%s|r%s",
            d.itemName, d.qty, FormatearOro(d.net), colorComp, d.buyer, tagFrec
        ))
    else
        local listaComp = {}
        for buyer, cant in pairs(tandaBuzon.compradores) do
            local bInfo = db.buyers[buyer]
            local esFrec = bInfo and bInfo.count > 2
            local etiqueta
            if esFrec then
                etiqueta = string.format("|cffffd100%s (%s%dx)|r", buyer, STAR_ICON, bInfo.count)
            elseif buyer == "Mercado" or buyer == "Desconocido" then
                etiqueta = string.format("|cffaaaaaa%s|r", buyer)
            else
                etiqueta = string.format("|cff66ccff%s|r", buyer)
            end
            if cant > 1 then
                etiqueta = etiqueta .. " x" .. cant
            end
            table.insert(listaComp, etiqueta)
        end

        print(string.format(
            "|cff00ff00[AlertaSubasta]|r Cobradas %d ventas por un total de %s | Compradores: %s",
            tandaBuzon.ventas,
            FormatearOro(tandaBuzon.oroTotal),
            table.concat(listaComp, ", ")
        ))
    end

    tandaBuzon.ventas = 0
    tandaBuzon.oroTotal = 0
    wipe(tandaBuzon.detalle)
    wipe(tandaBuzon.compradores)

    local kb = API:GetCacheSizeBytes() / 1024
    if kb >= db.config.maxCacheKB then
        if db.config.autoClearOnLimit then
            print(string.format(
                "|cffff8800[AlertaSubasta]|r Tu caché alcanzó %.1f KB (límite: %d KB) y se autolimpió automáticamente.",
                kb, db.config.maxCacheKB
            ))
            API:ClearCache(true)
            return
        else
            print(string.format(
                "|cffff8800[AlertaSubasta]|r Tu caché alcanzó %.1f KB (límite: %d KB). Abre /as -> Caché para limpiarlo.",
                kb, db.config.maxCacheKB
            ))
        end
    end

    API:Emit("CACHE_UPDATED", db)
end

local function AgendarResumenBuzon()
    if timerBuzon then
        timerBuzon:Cancel()
    end
    timerBuzon = C_Timer.NewTimer(1.5, MostrarResumenBuzon)
end

local function RegistrarVentaEnCache(tx)
    if not db then InitDB() end
    local fecha = date("%Y-%m-%d", tx.ts)

    db.totals.gold = db.totals.gold + tx.net
    db.totals.sales = db.totals.sales + 1

    db.daily[fecha] = db.daily[fecha] or { gold = 0, sales = 0 }
    db.daily[fecha].gold = db.daily[fecha].gold + tx.net
    db.daily[fecha].sales = db.daily[fecha].sales + 1

    db.items[tx.itemName] = db.items[tx.itemName] or { gold = 0, qty = 0, sales = 0, id = tx.itemID }
    db.items[tx.itemName].gold = db.items[tx.itemName].gold + tx.net
    db.items[tx.itemName].qty = db.items[tx.itemName].qty + tx.qty
    db.items[tx.itemName].sales = db.items[tx.itemName].sales + 1
    if tx.itemID and tx.itemID > 0 then
        db.items[tx.itemName].id = tx.itemID
    end

    -- Solo contabiliza compradores reales (excluye ventas anónimas de commodities)
    if not tx.anonymous then
        local b = db.buyers[tx.buyer]
        if not b then
            b = { count = 0, gold = 0, items = {} }
            db.buyers[tx.buyer] = b
        end
        b.count = b.count + 1
        b.gold = b.gold + tx.net
        b.items = b.items or {}

        local bi = b.items[tx.itemName]
        if not bi then
            bi = { count = 0, qty = 0, gold = 0 }
            b.items[tx.itemName] = bi
        end
        bi.count = bi.count + 1
        bi.qty = bi.qty + (tx.qty or 1)
        bi.gold = bi.gold + tx.net
    end

    -- Guarda el cobro en RAM para mostrarlo en la vista principal sin ocupar SavedVariables
    table.insert(ultimosCobros, 1, {
        itemName = tx.itemName,
        qty = tx.qty,
        net = tx.net,
        buyer = tx.buyer,
        ts = AhoraUnix(),
    })
    while #ultimosCobros > MAX_SESSION_ITEMS do
        table.remove(ultimosCobros)
    end

    tandaBuzon.ventas = tandaBuzon.ventas + 1
    tandaBuzon.oroTotal = tandaBuzon.oroTotal + tx.net
    tandaBuzon.compradores[tx.buyer] = (tandaBuzon.compradores[tx.buyer] or 0) + 1
    table.insert(tandaBuzon.detalle, {
        itemName = tx.itemName,
        qty = tx.qty,
        net = tx.net,
        buyer = tx.buyer,
    })

    AgendarResumenBuzon()
end

local function ProcesarCorreo(index, origen)
    if not index then return end
    local _, _, _, subject, money, _, daysLeft, hasItem = GetInboxHeaderInfo(index)
    if not subject then return end

    local clave = ConstruirClaveCorreo(index, subject, money, hasItem, daysLeft)
    if procesadosBuzon[clave] then return end

    local invoiceType, itemName, playerName, bid, _, deposit, consignment, _, _, _, count, commerceAuction =
        GetInboxInvoiceInfo(index)

    -- Reconstrucción aproximada de timestamp UTC (correos de AH duran 30 días)
    local ageSec = math.max(0, math.floor((30 - (daysLeft or 30)) * 86400))
    local tsAprox = AhoraUnix() - ageSec

    -- Caso A: Venta completada
    if (origen == "MONEY" or origen == "AUTO") and (money and money > 0) then
        local subjRaw = SOLD_MAIL_PATTERN and subject:match(SOLD_MAIL_PATTERN) or nil
        if invoiceType == "seller" or subjRaw then
            procesadosBuzon[clave]  = true

            local mailKey           = ConstruirClaveReciente(subject, money, daysLeft)
            abiertosBuzon[mailKey]  = true

            local subjName, subjQty = ExtraerNombreYCantidad(subjRaw)
            local invName, invQty   = ExtraerNombreYCantidad(itemName)
            local nombre            = (invName and invName ~= "") and invName or subjName or subject
            local cantidad          = (count and count > 0 and count)
                or (invQty and invQty > 0 and invQty)
                or (subjQty and subjQty > 0 and subjQty)
                or 1

            local esAnonimo         = (not playerName or playerName == "")
            local comprador         = esAnonimo and (commerceAuction and "Mercado" or "Desconocido") or playerName
            local cut               = consignment or 0
            local gross             = (bid and bid > 0) and bid or (money + cut - (deposit or 0))
            local net               = math.max(0, gross - cut)

            local tx                = {
                type = "S",
                ts = tsAprox,
                itemID = ResolverItemID(nombre, nil),
                itemName = nombre,
                qty = cantidad,
                net = net,
                cut = cut,
                buyer = comprador,
                anonymous = esAnonimo,
            }

            LimpiarRecientePorCorreo(mailKey, nombre)
            RegistrarVentaEnCache(tx)
            API:Emit("TRANSACTION", tx)
            return
        end
    end

    -- Caso B: Compra o Expiración (emitido para módulos como Logger)
    if (origen == "ITEM" or origen == "AUTO") and (hasItem and hasItem > 0) then
        local link = GetInboxItemLink(index, 1)
        local _, _, _, itemQty = GetInboxItem(index, 1)
        local wonRaw = WON_MAIL_PATTERN and subject:match(WON_MAIL_PATTERN) or nil
        local expRaw = EXPIRED_MAIL_PATTERN and subject:match(EXPIRED_MAIL_PATTERN) or nil

        if invoiceType == "buyer" or wonRaw then
            procesadosBuzon[clave]  = true
            local subjName, subjQty = ExtraerNombreYCantidad(wonRaw)
            local invName, invQty   = ExtraerNombreYCantidad(itemName)
            local nombre            = (invName and invName ~= "") and invName or subjName or "Objeto"
            local cantidad          = (count and count > 0 and count)
                or (itemQty and itemQty > 0 and itemQty)
                or (invQty and invQty > 0 and invQty)
                or (subjQty and subjQty > 0 and subjQty)
                or 1

            local esAnonimo         = (not playerName or playerName == "")
            local vendedor          = esAnonimo and (commerceAuction and "Mercado" or "Desconocido") or playerName

            API:Emit("TRANSACTION", {
                type = "B",
                ts = tsAprox,
                itemID = ResolverItemID(nombre, link),
                itemName = nombre,
                qty = cantidad,
                net = bid or 0,
                cut = 0,
                buyer = vendedor,
                anonymous = esAnonimo,
            })
        elseif expRaw then
            procesadosBuzon[clave] = true
            local subjName, subjQty = ExtraerNombreYCantidad(expRaw)
            local nombre = subjName or "Objeto"
            local cantidad = (itemQty and itemQty > 0 and itemQty)
                or (subjQty and subjQty > 0 and subjQty)
                or 1

            API:Emit("TRANSACTION", {
                type = "E",
                ts = tsAprox,
                itemID = ResolverItemID(nombre, link),
                itemName = nombre,
                qty = cantidad,
                net = 0,
                cut = 0,
                buyer = "EXPIRED",
                anonymous = true,
            })
        end
    end
end

-- Ganchos seguros al abrir o cobrar correos
hooksecurefunc("TakeInboxMoney", function(index)
    ProcesarCorreo(index, "MONEY")
end)

hooksecurefunc("TakeInboxItem", function(index)
    ProcesarCorreo(index, "ITEM")
end)

hooksecurefunc("AutoLootMailItem", function(index)
    ProcesarCorreo(index, "AUTO")
end)

local hookInboxClickOk = false
local hookOpenAllOk    = false

local function InstalarHooksBuzonUI()
    -- Al abrir un mensaje manualmente, se limpia de db.recent
    if not hookInboxClickOk and type(InboxFrame_OnClick) == "function" then
        hookInboxClickOk = true
        hooksecurefunc("InboxFrame_OnClick", function(self, index)
            if not index then return end
            local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(index)
            if subject and money and money > 0 then
                local mailKey = ConstruirClaveReciente(subject, money, daysLeft)
                abiertosBuzon[mailKey] = true
                local subjRaw = SOLD_MAIL_PATTERN and subject:match(SOLD_MAIL_PATTERN) or nil
                local subjName = ExtraerNombreYCantidad(subjRaw)
                LimpiarRecientePorCorreo(mailKey, subjName)
            end
        end)
    end

    -- Al pulsar "Abrir todo", se limpia db.recent de inmediato
    if not hookOpenAllOk and OpenAllMail and type(OpenAllMail.StartOpening) == "function" then
        hookOpenAllOk = true
        hooksecurefunc(OpenAllMail, "StartOpening", function()
            abriendoTodo = true
            if db and db.recent then
                wipe(db.recent)
                API:Emit("CACHE_UPDATED", db)
            end
        end)
    end
end

InstalarHooksBuzonUI()

-- =========================================================
-- 3. EVENTOS Y COMANDOS
-- =========================================================
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("BAG_UPDATE_DELAYED")
frame:RegisterEvent("CHAT_MSG_SYSTEM")
pcall(frame.RegisterEvent, frame, "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION")
frame:RegisterEvent("MAIL_SHOW")
frame:RegisterEvent("MAIL_INBOX_UPDATE")
frame:RegisterEvent("MAIL_SUCCESS")
frame:RegisterEvent("MAIL_CLOSED")
frame:RegisterEvent("AUCTION_HOUSE_SHOW")

frame:SetScript("OnEvent", function(self, event, arg1, arg2)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        InitDB()
        IndexarBolsas()
        if API.InitUI then API:InitUI() end
    elseif event == "BAG_UPDATE_DELAYED" then
        IndexarBolsas()
    elseif event == "CHAT_MSG_SYSTEM" and SOLD_CHAT_PATTERN then
        if not EsAccesible(arg1) then
            DebugLog("CHAT_MSG_SYSTEM bloqueado por WoW (secret string).")
            return
        end
        local msgLimpio = type(arg1) == "string" and arg1:gsub("[%s\r\n]+$", "") or ""
        local rawItem = msgLimpio:match(SOLD_CHAT_PATTERN)
        if rawItem then
            ultimoAvisoVentaTS = GetTime and GetTime() or 0
            local cleanName = ExtraerNombreYCantidad(rawItem) or rawItem
            DebugLog("Venta detectada via CHAT_MSG_SYSTEM: " .. tostring(cleanName))
            EncolarVentaEnVivo(cleanName)
        end
    elseif event == "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION" then
        if not EsAccesible(arg1) then
            DebugLog("AH_FORMATTED_NOTIFICATION bloqueado (secret value).")
            return
        end
        local soldEnum = (Enum and Enum.AuctionHouseNotification and Enum.AuctionHouseNotification.AuctionSold) or 4
        DebugLog("AH_FORMATTED_NOTIFICATION tipo=" .. tostring(arg1))
        if arg1 == soldEnum then
            local nombreTexto = nil
            if EsAccesible(arg2) and type(arg2) == "string" and arg2 ~= "" then
                local msgLimpio = arg2:gsub("[%s\r\n]+$", "")
                local rawItem = (SOLD_CHAT_PATTERN and msgLimpio:match(SOLD_CHAT_PATTERN)) or msgLimpio
                nombreTexto = ExtraerNombreYCantidad(rawItem) or rawItem
            end
            C_Timer.After(0.15, function()
                local ahora = GetTime and GetTime() or 0
                if (ahora - ultimoAvisoVentaTS) < 1.5 then return end
                ultimoAvisoVentaTS = ahora
                DebugLog("Venta detectada via AH_FORMATTED_NOTIFICATION: " .. tostring(nombreTexto))
                EncolarVentaEnVivo(nombreTexto or "Subasta vendida")
            end)
        end
    elseif event == "MAIL_SHOW" then
        InstalarHooksBuzonUI()
        wipe(procesadosBuzon)
        wipe(solicitadosTexto)
        wipe(abiertosBuzon)
        abriendoTodo = false
        local numItems, totalItems = GetInboxNumItems()
        ultimoConteoBuzon = numItems or 0
        ultimoTotalBuzon = totalItems or ultimoConteoBuzon
        IndexarBolsas()
        PrecargarFacturasSubasta()
    elseif event == "MAIL_INBOX_UPDATE" then
        local numItems, totalItems = GetInboxNumItems()
        numItems = numItems or 0
        totalItems = totalItems or numItems
        if numItems ~= ultimoConteoBuzon or totalItems ~= ultimoTotalBuzon then
            wipe(procesadosBuzon)
            wipe(solicitadosTexto)
            ultimoConteoBuzon = numItems
            ultimoTotalBuzon = totalItems
        end
        PrecargarFacturasSubasta()
        SincronizarRecientesDesdeBuzon()
    elseif event == "MAIL_SUCCESS" then
        wipe(procesadosBuzon)
        wipe(solicitadosTexto)
    elseif event == "MAIL_CLOSED" then
        wipe(procesadosBuzon)
        wipe(solicitadosTexto)
        wipe(abiertosBuzon)
        abriendoTodo = false
        ultimoConteoBuzon = 0
        ultimoTotalBuzon = 0
    elseif event == "AUCTION_HOUSE_SHOW" then
        IndexarBolsas()
    end
end)

SLASH_ALERTASUBASTA1 = "/as"
SLASH_ALERTASUBASTA2 = "/alertasubasta"
SlashCmdList["ALERTASUBASTA"] = function(msg)
    if not db then InitDB() end
    local cmd, arg = (msg or ""):match("^(%S+)%s*(.-)$")
    cmd = cmd and cmd:lower() or ""

    if cmd == "" then
        if API.ToggleUI then API:ToggleUI() end
    elseif cmd == "test" then
        local obj = (arg ~= "") and arg or "Cuero ligero"
        EncolarVentaEnVivo(obj)
    elseif cmd == "cooldown" then
        local seg = tonumber(arg)
        if seg and seg >= 0 then
            db.config.cooldown = math.floor(seg)
            print("|cff00ff00[AlertaSubasta]|r Ventana de agrupación fijada en " .. db.config.cooldown .. "s.")
        else
            print("|cff00ff00[AlertaSubasta]|r Uso: /as cooldown <segundos> (actual: " .. db.config.cooldown .. "s)")
        end
    elseif cmd == "limite" then
        local kb = tonumber(arg)
        if kb and kb >= 5 then
            db.config.maxCacheKB = math.floor(kb)
            print("|cff00ff00[AlertaSubasta]|r Límite de caché fijado en " .. db.config.maxCacheKB .. " KB.")
            API:Emit("CACHE_UPDATED", db)
        else
            print("|cff00ff00[AlertaSubasta]|r Uso: /as limite <KB> (actual: " .. db.config.maxCacheKB .. " KB)")
        end
    elseif cmd == "limpiar" then
        StaticPopup_Show("ALERTASUBASTA_CLEAR_CACHE")
    elseif cmd == "debug" then
        debugMode = not debugMode
        print("|cff00ff00[AlertaSubasta]|r Modo debug " ..
            (debugMode and "|cff55ff55ACTIVADO|r" or "|cffff5555DESACTIVADO|r") .. ".")
    else
        print(
            "|cff00ff00[AlertaSubasta]|r Comandos: /as (ventana), /as test, /as cooldown <seg>, /as limite <KB>, /as limpiar, /as debug")
    end
end
