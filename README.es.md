# AlertaSubasta

[![English](https://img.shields.io/badge/Language-English-blue)](README.md)

**AlertaSubasta** es un addon ligero para World of Warcraft (Classic / Forever — Interfaz `16001`) que ofrece alertas de subasta agrupadas en vivo, notificaciones de compradores al cobrar en el buzón y un mini auditor personal de ganancias.

---

## Características

- **Alertas de venta en vivo (Leading + Throttle)**
  - Al concretarse tu primera venta reproduce el sonido de monedas, muestra un aviso en pantalla (`RaidWarningFrame`) e imprime el detalle en el chat.
  - Agrupa ventas consecutivas rápidas en un solo resumen dentro de una ventana configurable (por defecto `60s`) para evitar spam visual y de sonido.
- **Intercepción de buzón y compradores**
  - Engancha de forma segura (`hooksecurefunc`) a `TakeInboxMoney`, `TakeInboxItem` y `AutoLootMailItem` (funciona con clic normal, Shift-clic y **Abrir todo**).
  - Precarga facturas únicamente en correos de subasta sin tocar correos personales.
  - Resume múltiples cobros con un debounce de `1.5s` mostrando ganancia neta, comprador (o `Mercado` en commodities anónimas) y una estrella de comprador frecuente (`> 2` compras).
- **Interfaz limpia de 3 pestañas y redimensionable (`/as`)**
  - **Ventas**: vista principal sin tecnicismos con resumen de oro ganado, notificaciones de ventas pendientes (se limpian automáticamente al abrir un correo o pulsar **Abrir todo**) y últimos cobros de la sesión actual (solo en RAM).
  - **Estadísticas**: Top 5 artículos que más oro generaron, artículo más vendido por unidades, compradores más frecuentes junto con su artículo más comprado y ganancias diarias de los últimos 5 días.
  - **Caché**: barra de uso del almacenamiento respecto al límite de `1 MB (1024 KB)` por defecto, opción de autolimpieza automática al alcanzar el límite (conservando el diccionario de IDs de objetos aprendidos) y botón de limpieza manual con confirmación.
  - Ventana movible arrastrando el panel, redimensionable desde la esquina inferior derecha y **clic derecho** en esa esquina para restaurar el tamaño por defecto.
- **Compatible con múltiples idiomas**
  - Construye los patrones dinámicamente a partir de las cadenas globales del cliente (`ERR_AUCTION_SOLD_S`, `AUCTION_SOLD_MAIL_SUBJECT`, `AUCTION_WON_MAIL_SUBJECT`, `AUCTION_EXPIRED_MAIL_SUBJECT`).

---

## Instalación

1. Descarga o clona este repositorio.
2. Copia la carpeta `AlertaSubasta` dentro de tu carpeta de AddOns de WoW, por ejemplo:
   ```text
   World of Warcraft\_forever_\Interface\AddOns\AlertaSubasta
   ```
   *(Asegúrate de que `AlertaSubasta.toc` quede directamente dentro de `AlertaSubasta`.)*
3. Inicia el juego o ejecuta `/reload`.

---

## Comandos

| Comando | Descripción |
| --- | --- |
| `/as` o `/alertasubasta` | Abre o cierra la ventana de AlertaSubasta |
| `/as test [objeto]` | Dispara una alerta de prueba en vivo (por defecto `Cuero ligero`) |
| `/as cooldown <segundos>` | Configura la ventana de agrupación en vivo (`0` = sin agrupación, por defecto `60`) |
| `/as limite <KB>` | Cambia el límite de caché personal en KB (mínimo `5`, por defecto `1024` / 1 MB) |
| `/as limpiar` | Abre el diálogo de confirmación para limpiar el caché personal |
| `/as debug` | Activa o desactiva mensajes de diagnóstico de eventos y sonido en el chat |

---

## Limitaciones conocidas

- **Alertas en vivo dentro de mazmorras, bandas o combate (*Secret Values*)**:
  - En clientes modernos de WoW (`12.0+` / Forever `16001`), Blizzard convierte los mensajes de `CHAT_MSG_SYSTEM` en `<secret string>` cuando estás dentro de mazmorras, bandas o en combate activo. El chat nativo del juego sí puede mostrarlos, pero **ningún addon tiene permiso para leerlos o procesarlos**.
  - Por esta restricción del cliente, las alertas sonoras o en pantalla en tiempo real pueden no dispararse dentro de instancias o combate (salvo que el cliente dispare `AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION` sin bloqueo).
  - **No se pierde ninguna venta ni estadística**: toda la contabilidad real (oro neto, cantidades, totales diarios y compradores) se registra directamente desde el buzón al abrir o cobrar tus correos.

---

## Estructura del proyecto

```text
AlertaSubasta/
├── AlertaSubasta.toc     # Manifiesto del addon (Interface: 16001, SavedVariables: AlertaSubastaDB)
├── AlertaSubasta.lua     # Lógica principal, alertas agrupadas, hooks de buzón y API de eventos
└── AlertaSubasta_UI.lua  # Interfaz redimensionable de 3 pestañas (Ventas, Estadísticas, Caché)
```

---

## Autor

- **Reve** — Versión `1.1.0`
