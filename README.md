# Mihomo Control
Fork from mdj2812/mihomo-control.

Monitor and control a Mihomo (Clash Meta) instance right from the Noctalia
bar: live traffic, proxy mode, proxy-group selection, latency tests and active
connections. It talks to the Mihomo external controller, which can run on this
machine (`127.0.0.1`) or on a remote host — just configure the IP, port and
secret.

## Plugin

| Field   | Value                       |
| ------- | --------------------------- |
| ID      | `mdj2812/mihomo-control`    |
| Entries | Bar widget: `widget`; panels: `panel`, `panel-attached`; service: `service`; shortcut: `mode` |

## Requirements

- Network access to the Mihomo external controller (local or remote)
- On `PATH` (declared in `plugin.toml` `dependencies`):
  - `jq` — project oversized `/connections` and `/proxies` API responses during polling
  - `curl` — read the `Subscription-Userinfo` header of the subscription URL
- `systemctl` for the status chip, and either `pkexec` (polkit agent in the
  session) or passwordless `sudo` to elevate it. The unit name follows the host
  OS: `mihomo.service` on openSUSE and most distributions, `clash-meta.service`
  on Fedora (override with the advanced **Service unit** setting)

## Usage

Add the **Mihomo Control** widget from the Add-widget picker. By default it
shows the current proxy mode (rule / global / direct). **Widget label** can
instead show nothing, download speed, upload speed, both rates, or the active
connection count. It can also show the first visible proxy group's current
selection or its selected latency, falling back to that group's best known
member latency. Its size and color presentation are also configurable. Hover it
for the connection status, live download and upload rates, connection count and
each proxy group's current selection. Left-click the widget to toggle the
control panel using the configured **Panel placement**. Both variants can also
be opened directly:

```sh
noctalia msg panel-toggle mdj2812/mihomo-control:panel
noctalia msg panel-toggle mdj2812/mihomo-control:panel-attached
```

The first command opens the centered floating panel; the second opens the
variant attached to the bar.

The panel lets you switch the proxy mode (rule / global / direct), start or stop
the Mihomo service, refresh the status, and manage every proxy group. Next to the
mode switch sits the **global selector**: it lists the members of the GLOBAL
policy group, applies them with `PUT /proxies/GLOBAL`, and stays disabled unless
the mode is *global*. GLOBAL itself is not listed as a group card. The status
chip in the top right is a button: **left-click restarts** the systemd unit
(`pkexec systemctl restart <unit>`), and **right-click keeps the start/stop
toggle** — `stop` while mihomo is *Online*, `start` otherwise. The coloured dot
beside the button (green online, amber connecting, red offline) is a plain
read-out with no click handler, so only the labelled button reacts to the
pointer. A restart is the one-click fix for a hung controller or a config that was reloaded on disk, and
it also starts the unit when it is not running. The command is sent silently —
the polkit agent owned by your session draws the authorization prompt, no
terminal window is opened. When `pkexec` is unavailable the plugin falls back to
`sudo -n systemctl ...`, so a passwordless sudo rule still works. The unit is
resolved right before the command runs, from `/etc/os-release`:
`clash-meta.service` on Fedora (including RHEL rebuilds that name Fedora in
`ID_LIKE`), `mihomo.service` everywhere else. The chip's tooltip shows the unit
in use, and the advanced **Service unit** setting forces either name. As soon as
the command reports success the plugin re-polls version, configs, connections,
proxy groups and the subscription quota — the same pass the refresh button
runs — so the panel settles immediately instead of waiting for the next tick.
A restart is the exception: the chip shows *Connecting* for the couple of
seconds the controller needs to come back and the regular poll re-confirms it,
rather than briefly reporting a failed request as *Offline*.
Use the **Server** dropdown to switch between saved controller profiles (host, port,
secret, TLS).
**Manage** edits the active profile; profiles and per-server proxy-group order
are stored in the plugin data directory. Right-click the refresh button to
reload the whole plugin; left-click only re-polls the controller. Each group card
takes a full panel-width row and lists all of its members in two columns with
their latency — sourced from mihomo's health checks and refreshed by the group's
**Test latency** button. Each card also
shows an overall latency (the selected member's, or the best tested one) right
in its subtitle, visible without expanding. Member lists are collapsed by
default; click a group header to expand it. Click a member to select it; the
current selection is marked with a dot. Use **Test all** next to the Proxy
groups heading to run a latency test on every group at once. Drag a card by
its ☰ grip over another card to reorder the groups. The nearest insertion gap
opens to preview the resulting layout before drop. The custom display order
survives controller polling and plugin restarts.

Add the **Mihomo: Rule** shortcut from Settings → Control Center shortcuts to
quickly toggle between rule and global mode.

Before the widget shows anything, enable the plugin's `service` entry — it owns
all communication with the external controller and streams the traffic data.

## Settings

| Setting             | Type    | Default      | Description                                                                 |
| ------------------- | ------- | ------------ | --------------------------------------------------------------------------- |
| Host                | string  | `127.0.0.1`  | Hostname or IP of the Mihomo external controller.                           |
| Port                | string  | `9090`       | Port of the Mihomo external controller.                                     |
| Secret              | string  | *(empty)*    | `secret` from your Mihomo config; empty when authentication is disabled.    |
| HTTPS               | bool    | off          | Use `https://` (external-controller-tls or a TLS reverse proxy).            |
| Allow insecure TLS  | bool    | off          | Skip certificate verification for self-signed TLS controllers.              |
| Test URL            | string  | `https://www.gstatic.com/generate_204` | URL used for latency tests; empty uses each group's configured test URL. |
| Subscription URL    | string  | *(empty)*    | Subscription link whose `Subscription-Userinfo` header supplies the used/total quota. |
| Quota refresh       | int     | `5`          | Minutes between subscription-quota polls (1–120).                           |
| Refresh interval    | int     | `2`          | Seconds between status polls (1–60); traffic rates stream in real time.     |
| Panel placement     | select  | `floating`   | Open the control panel centered on screen or attached to the bar widget.    |
| Widget label        | select  | `mode`       | Show nothing, mode, traffic, connections, or first-group proxy/latency.     |
| Icon size           | int     | `16`         | Bar icon size in pixels (10–32).                                            |
| Icon color mode     | select  | `status`     | Color the Mihomo glyph by connection status or use a custom color.          |
| Icon color          | color   | `primary`    | Color used by the tintable Mihomo glyph.                                    |

## IPC

The service exposes two IPC events for scripting and debugging:

```sh
noctalia msg plugin mdj2812/mihomo-control:service all refresh
noctalia msg plugin mdj2812/mihomo-control:service all cmd '{"op":"mode","mode":"global"}'
```

`refresh` re-polls version, config, connections, proxy groups and the
subscription quota. `cmd` accepts the same command tables the panel sends (`mode`, `select`,
`delay_test`, `delay_test_all`, `reorder_group`, `service`, `close_connections`,
`refresh`, `select_server`, `save_server`, `delete_server`).
`self-test` runs in-process checks for group ordering, traffic dedup helpers,
subscription-header parsing, and watchdog interval setup; results are published
to `mihomo.self_test`.

## Testing

Offline unit tests (plain Lua, no running shell required):

```sh
cd mihomo-control
lua5.4 tests/group_order_test.lua
noctalia plugins lint .
```

Full smoke test (adds live IPC when Noctalia is running):

```sh
./mihomo-control/tests/smoke.sh
```

Runtime self-test against the loaded service:

```sh
noctalia msg plugin mdj2812/mihomo-control:service all self-test
```

## Notes

- The plugin talks HTTP to the configured external controller and shells out to
  `jq` to project oversized `/connections` and `/proxies` responses so polling
  stays within Noctalia's Luau CPU budget. It also runs
  `noctalia msg plugins disable` / `enable` when the panel refresh button is
  right-clicked. It writes server profiles and per-server proxy-group display
  order (group names, never the secret) to its Noctalia plugin data directory.
  Reordering does not modify the Mihomo configuration.
- The bar widget uses a tintable glyph traced from the Clash cat silhouette. By
  default it is green online, amber while connecting and red offline; **Icon
  color mode** can instead apply one custom color. The panel keeps the official
  neutral logo next to its own status indicator.
- The traffic rate uses mihomo's streaming `GET /traffic` endpoint; status,
  connections and proxy groups are polled every refresh interval.
- The secret is stored in your Noctalia config and sent as the standard
  `Authorization: Bearer <secret>` header. It is sent in plain text unless
  HTTPS is enabled — use HTTPS for remote controllers.
- The controller API does not expose subscription accounting, so the quota in
  the traffic card comes from the HTTP response header of the **Subscription
  URL**: `Subscription-Userinfo: upload=…; download=…; total=…; expire=…`.
  `curl -o /dev/null -D -` reads the headers only, so the subscription payload
  is never loaded into the plugin; used = upload + download, a `total` of 0
  means no data cap, and `expire` shows up in the label's tooltip. Polled every
  **Quota refresh** minutes (1–120, default 5), and immediately after you change
  either that interval or the URL. Byte counts written as `100.00 GB` are
  understood as well.
- The status chip controls the systemd unit directly: it runs
  `pkexec systemctl start|stop mihomo.service` silently, letting the session's
  polkit agent ask for authorization, with `sudo -n` as the fallback when
  `pkexec` is missing. There is no API endpoint that stops the core, so
  process control lives outside the controller API.
- A latency test where every node fails is reported as *all nodes timed out*:
  mihomo answers the delay endpoint with HTTP 504 in that case. If that keeps
  happening, set **Test URL** to an endpoint your network can reach.

## Development

- `service.luau` — headless API backend, publishes `mihomo.*` state.
- `group_logic.luau` — pure helpers for group ordering and traffic dedup (unit-tested).
- `widget.luau` — bar widget (rates + tooltip).
- `panel.luau` — control panel.
- `shortcut.luau` — rule/global mode toggle.
- `fonts/` — reviewable vector source and generated tintable Mihomo glyph font.
- `translations/` — user-facing strings.
