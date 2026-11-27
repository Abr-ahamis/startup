# Sway Keybindings

**Super** means the Windows / Meta key. Primary bindings are defined in [`sway/.config/sway/config`](sway/.config/sway/config).

## 01. Main menu and applications

| Shortcut | Action |
| --- | --- |
| Super + Space | Main application menu |
| Super + Alt + Space | Four-column application grid |
| Super + Escape | System / power menu |
| Super + Ctrl + L | Lock screen |
| Super + Enter | Preferred terminal |
| Super + Alt + Enter | Secondary terminal |
| Super + Shift + Enter | Preferred browser |
| Super + Shift + F | File manager |
| Super + Shift + N | Neovim |
| Super + Shift + C | VS Code / VSCodium |
| Super + Shift + O | Obsidian |
| Super + Shift + T | Telegram (`/opt/Telegram/./Telegram`) |
| Super + Shift + / | KeePassXC |
| Alt + Shift + M | Preferred editor |
| Alt + Shift + S, Print | Screenshot |

## 02. Window management

| Shortcut | Action |
| --- | --- |
| Super + W / Q | Close focused window |
| Ctrl + Alt + Delete | Close all application windows |
| Super + T | Toggle floating / tiling |
| Super + O | Toggle sticky floating |
| Super + F | Fullscreen |
| Super + A | Focus parent |

## 03. Window navigation

| Shortcut | Action |
| --- | --- |
| Super + Arrow | Focus in that direction |
| Super + Shift + Arrow | Move window in that direction |
| Super + Shift + Ctrl + Arrow | Move window to another output |
| Super + Shift + Alt + Arrow | Move workspace to another output |

## 04. Layout management

| Shortcut | Action |
| --- | --- |
| Super + J | Toggle horizontal / vertical split |
| Super + L | Cycle split-horizontal, split-vertical, tabbed, stacking |
| Super + Alt + L | Cycle those layouts in reverse |

## 05. Workspace management

| Shortcut | Action |
| --- | --- |
| Super + 1–0 | Switch to workspace 1–10 |
| Super + Shift + 1–0 | Move window and follow |
| Super + Shift + Alt + 1–0 | Move window without following |
| Super + Tab / Shift + Tab | Next / previous workspace |
| Super + Ctrl + Tab | Return to previous workspace |

## 06. Scratchpad management

| Shortcut | Action |
| --- | --- |
| Super + S | Show scratchpad |
| Super + Alt + S | Send focused window to scratchpad |

## 07. Window resizing

| Shortcut | Action |
| --- | --- |
| Super + R | Enter resize mode |
| Super + - / = | Expand / shrink width |
| Super + Shift + - / = | Shrink / expand height |
| Super + Alt + - / = | Smaller 5 px adjustments |
| Super + Ctrl + - / = | Larger 30 px adjustments |

## 08. Monitor management

| Shortcut | Action |
| --- | --- |
| Ctrl + Alt + Tab / Shift + Tab | Focus next / previous output |
| Super + Shift + Ctrl + Arrow | Move window to another output |
| Super + Shift + Alt + Arrow | Move workspace to another output |

## 09. System and power controls

| Shortcut | Action |
| --- | --- |
| Ctrl + Alt + R | Reload Sway |
| Ctrl + Alt + E | Log out to the GDM login screen |
| Ctrl + Alt + T | System monitor (legacy shortcut) |
| Ctrl + Alt + Shift + P | Terminal power menu |
| Ctrl + Alt + Shift + Delete | Turn off display outputs |
| Ctrl + Alt + N | Toggle night light |
| Ctrl + Shift + Super + Q / A / S | Power off / reboot / suspend |

## 10. Network and hardware menus

| Shortcut | Action |
| --- | --- |
| Super + Ctrl + A | Audio / volume-brightness menu |
| Super + Ctrl + B | Bluetooth menu |
| Super + Ctrl + N | Wi-Fi / network menu |
| Super + Ctrl + P | Power panel |
| XF86RFKill | Toggle Wi-Fi radio |

## 11. Notifications and clipboard

| Shortcut | Action |
| --- | --- |
| Super + Ctrl + V | Clipboard history |
| Ctrl + Alt + , | Close latest notification |
| Ctrl + Alt + Shift + , | Close all notifications |
| Ctrl + Alt + . | Pause / resume notifications |

## 12. Audio and brightness

Volume keys adjust by 5%; Alt + volume adjusts by 1%. Brightness keys retain the existing controls, including 1% adjustments.

## 13. Screenshot and capture

Alt + Shift + S and Print launch the screenshot tool.

## 14. Mouse controls

| Shortcut | Action |
| --- | --- |
| Super + Left mouse | Drag window |
| Super + Right mouse | Resize window |
| Super + Scroll | Switch workspaces |

Sway supports split-horizontal, split-vertical, tabbed, and stacking layouts. It has no direct equivalent for Omarchy's dwindle, scrolling, grouping, or pseudo-window layouts.
