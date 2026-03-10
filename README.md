# Wi-Fi Inventory Helper

A terminal-based Wi-Fi inventory and logging helper for Linux systems such as Kali.

This project is designed for **safe wireless discovery and inventory**. It helps you view interfaces, scan nearby access points, filter by channel, display inventory details, save logs, manage saved logs, and run common manual commands from inside the menu.

---

## Features

- View all network interfaces
- View wireless interfaces
- Select a wireless interface
- Set or clear a channel filter
- Basic AP scan with `iwlist`
- Detailed AP inventory view using `nmcli`
- Show:
  - BSSID
  - Channel
  - Encryption
  - Vendor
  - ESSID
- Save logs as:
  - TXT
  - CSV
  - HTML
- Log maintenance menu:
  - View logs
  - View newest log
  - Delete one log
  - Delete all logs
  - Delete by file type
  - Show log folder
  - Show log counts
- Manual command runner:
  - Preset commands
  - Direct command entry
  - Interactive `nano` support

---

## Purpose

This script is intended for:

- Wi-Fi inventory
- local wireless visibility checks
- documenting nearby access points
- organizing scan results
- learning interface and wireless tooling basics

It is **not** intended for monitor-mode targeting, capture automation, or offensive workflows.

---

## Requirements

Install the recommended packages first:

```bash
sudo apt update
sudo apt install net-tools wireless-tools iw network-manager ieee-data nano

Install chmod +x wifi_.sh
Run ./wifi_.sh
