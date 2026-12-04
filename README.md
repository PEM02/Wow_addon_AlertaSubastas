# AlertaSubasta

[![Español](https://img.shields.io/badge/Idioma-Espa%C3%B1ol-blue)](README.es.md)

**AlertaSubasta** is a lightweight World of Warcraft addon (Classic / Forever — Interface `16001`) that provides grouped live auction sale alerts, mailbox buyer notifications, and a clean personal auction earnings auditor.

---

## Features

- **Live Sale Alerts (Leading + Throttle)**
  - Immediately plays the coin sound, displays a screen banner (`RaidWarningFrame`), and prints to chat on your first sale.
  - Groups rapid consecutive sales into a single summary within a configurable cooldown window (default: `60s`) to prevent chat and audio spam.
- **Mailbox Interception & Buyer Tracking**
  - Hooks `TakeInboxMoney`, `TakeInboxItem`, and `AutoLootMailItem` cleanly with `hooksecurefunc` (compatible with single-click, Shift-click, and **Open All**).
  - Preloads Auction House invoice data selectively for AH mails without touching personal mail.
  - Groups multiple collected sales with a `1.5s` debounce summary in chat showing net profit, buyer name (or `Mercado` for anonymous commodity sales), and a frequent-buyer badge (`> 2` purchases).
- **Clean 3-Tab Resizable UI (`/as`)**
  - **Ventas (Sales)**: Clean, non-technical view showing total earnings, pending sale notifications (automatically cleared when opening mails or clicking **Open All**), and recently collected sales from the current session (kept in RAM only).
  - **Estadísticas (Statistics)**: Top 5 highest-earning items, most sold item by unit count, top frequent buyers alongside their most-purchased item, and daily earnings over the last 5 recorded days.
  - **Caché (Cache)**: Storage usage progress bar against the `1 MB (1024 KB)` default limit, toggleable automatic cache cleanup upon reaching the limit (preserving learned item IDs), and manual cache reset with confirmation.
  - Drag the window to move it, drag the bottom-right corner to resize freely, or **right-click** the resize corner to restore the default size.
- **Locale-Safe Patterns**
  - Builds patterns dynamically from WoW's built-in global strings (`ERR_AUCTION_SOLD_S`, `AUCTION_SOLD_MAIL_SUBJECT`, `AUCTION_WON_MAIL_SUBJECT`, `AUCTION_EXPIRED_MAIL_SUBJECT`), working across supported client languages.

---

## Installation

1. Download or clone this repository.
2. Copy the `AlertaSubasta` folder into your WoW AddOns directory, for example:
   ```text
   World of Warcraft\_forever_\Interface\AddOns\AlertaSubasta
   ```
   *(Make sure `AlertaSubasta.toc` is directly inside the `AlertaSubasta` folder.)*
3. Launch the game or run `/reload`.

---

## Slash Commands

| Command | Description |
| --- | --- |
| `/as` or `/alertasubasta` | Toggle the AlertaSubasta window |
| `/as test [item]` | Trigger a simulated live sale alert (defaults to `Cuero ligero`) |
| `/as cooldown <seconds>` | Set the live alert grouping window (`0` = instant alerts, default: `60`) |
| `/as limite <KB>` | Set the personal cache limit in KB (minimum `5`, default: `1024` / 1 MB) |
| `/as limpiar` | Open the confirmation dialog to clear the personal cache |
| `/as debug` | Toggle live sale event & sound debug messages in chat |

---

## Known Limitations

- **Live alerts inside dungeons, raids, or combat (WoW Secret Values)**:
  - On modern WoW clients (`12.0+` / Forever `16001`), Blizzard converts `CHAT_MSG_SYSTEM` payloads into protected `<secret string>` values while inside dungeons, raids, or active combat. Blizzard's default chat frame can still display the system message, but **no addon is allowed to read or parse it**.
  - Because of this client-side restriction, live sound/screen alerts may not fire during instanced content or combat (unless `AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION` fires cleanly).
  - **No sales or stats are lost**: all earnings, item counts, daily totals, and buyer tracking are recorded reliably from the mailbox API when you open or collect your mail.

---

## Project Structure

```text
AlertaSubasta/
├── AlertaSubasta.toc     # Addon manifest (Interface: 16001, SavedVariables: AlertaSubastaDB)
├── AlertaSubasta.lua     # Core logic, live alert throttling, mailbox hooks & event bus API
└── AlertaSubasta_UI.lua  # Resizable 3-tab UI (Ventas, Estadísticas, Caché)
```

---

## Author

- **Reve** — Version `1.1.0`
