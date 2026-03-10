#!/usr/bin/env bash
set -u
set -o pipefail

# =============================================================================
# WIFI INVENTORY HELPER
# Safe discovery / inventory workflow
# =============================================================================



# =============================================================================
# GLOBAL SETTINGS
# =============================================================================

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

WIFI_IFACE=""
CHANNEL_FILTER=""
LOG_DIR="$HOME/wifi_inventory_logs"

# GLOBAL SETTINGS ENDS HERE
# =============================================================================



# =============================================================================
# UI HELPERS
# =============================================================================

info()  { printf "${CYAN}[*] %s${NC}\n" "$*"; }
ok()    { printf "${GREEN}[+] %s${NC}\n" "$*"; }
warn()  { printf "${YELLOW}[!] %s${NC}\n" "$*"; }
err()   { printf "${RED}[!] %s${NC}\n" "$*" >&2; }

pause() {
  printf "\nPress Enter to continue..."
  read -r _
}

# UI HELPERS ENDS HERE
# =============================================================================



# =============================================================================
# GENERAL HELPERS
# =============================================================================

ensure_log_dir() {
  mkdir -p "$LOG_DIR" 2>/dev/null || {
    err "Could not create log directory: $LOG_DIR"
    return 1
  }
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    err "Missing command: $1"
    return 1
  }
}

html_escape() {
  local s="${1:-}"
  s="${s//&/&amp;}"
  s="${s//</&lt;}"
  s="${s//>/&gt;}"
  s="${s//\"/&quot;}"
  s="${s//\'/&#39;}"
  printf '%s' "$s"
}

csv_escape() {
  local s="${1:-}"
  s="${s//\"/\"\"}"
  printf '"%s"' "$s"
}

view_text_file() {
  local file="$1"

  clear
  printf "============================================================\n"
  printf "Viewing: %s\n" "$file"
  printf "============================================================\n\n"

  cat "$file"

  printf "\n============================================================\n"
  printf "END OF FILE\n"
  printf "============================================================\n"
  pause
}

confirm_action() {
  local prompt="${1:-Are you sure?}"
  local ans
  read -rp "$prompt (y/N): " ans
  case "${ans:-}" in
    y|Y) return 0 ;;
    *) return 1 ;;
  esac
}

# GENERAL HELPERS ENDS HERE
# =============================================================================



# =============================================================================
# INTERFACE FUNCTIONS
# =============================================================================

list_all_interfaces() {
  info "Showing all network interfaces..."

  if command -v ifconfig >/dev/null 2>&1; then
    ifconfig -a
  else
    ip addr show
  fi
}

list_wireless_interfaces() {
  info "Showing wireless interfaces..."

  if command -v iw >/dev/null 2>&1; then
    iw dev
  elif command -v iwconfig >/dev/null 2>&1; then
    iwconfig 2>/dev/null
  else
    err "Neither 'iw' nor 'iwconfig' is installed."
    return 1
  fi
}

pick_wireless_iface() {
  local ifaces=()
  local chosen
  local choice
  local i

  if command -v iw >/dev/null 2>&1; then
    while IFS= read -r line; do
      [ -n "$line" ] && ifaces+=("$line")
    done < <(iw dev 2>/dev/null | awk '$1=="Interface"{print $2}')
  fi

  if [ "${#ifaces[@]}" -eq 0 ]; then
    warn "Could not auto-detect wireless interfaces."
    read -rp "Enter interface manually (example: wlan0, wlan1) or B to go back: " chosen

    case "${chosen:-}" in
      [Bb]) return 1 ;;
    esac

    [ -n "$chosen" ] || {
      warn "No interface entered."
      return 1
    }

    WIFI_IFACE="$chosen"
    ok "Selected interface: $WIFI_IFACE"
    return 0
  fi

  printf "\nAvailable wireless interfaces:\n\n"

  i=1
  for iface in "${ifaces[@]}"; do
    printf "  %d) %s\n" "$i" "$iface"
    i=$((i + 1))
  done

  printf "\n  B) Back\n\n"

  read -rp "Choose interface number: " choice

  case "${choice:-}" in
    [Bb]) return 1 ;;
  esac

  [[ "$choice" =~ ^[0-9]+$ ]] || {
    warn "Invalid selection."
    return 1
  }

  if [ "$choice" -lt 1 ] || [ "$choice" -gt "${#ifaces[@]}" ]; then
    warn "Selection out of range."
    return 1
  fi

  WIFI_IFACE="${ifaces[$((choice - 1))]}"
  ok "Selected interface: $WIFI_IFACE"
}

show_selected_iface() {
  if [ -n "${WIFI_IFACE:-}" ]; then
    ok "Current selected wireless interface: $WIFI_IFACE"
  else
    warn "No wireless interface selected yet."
  fi
}

# INTERFACE FUNCTIONS ENDS HERE
# =============================================================================



# =============================================================================
# CHANNEL FILTER FUNCTIONS
# =============================================================================

set_channel_filter() {
  local choice

  printf "\nCurrent channel filter: %s\n\n" "${CHANNEL_FILTER:-<none>}"
  read -rp "Enter channel number, C to clear, or B to go back: " choice

  case "${choice:-}" in
    [Bb]) return 1 ;;
    [Cc])
      CHANNEL_FILTER=""
      ok "Channel filter cleared."
      return 0
      ;;
  esac

  [[ "$choice" =~ ^[0-9]+$ ]] || {
    warn "Invalid channel."
    return 1
  }

  CHANNEL_FILTER="$choice"
  ok "Channel filter set to: $CHANNEL_FILTER"
}

show_channel_filter() {
  if [ -n "${CHANNEL_FILTER:-}" ]; then
    ok "Current channel filter: $CHANNEL_FILTER"
  else
    warn "No channel filter set."
  fi
}

# CHANNEL FILTER FUNCTIONS ENDS HERE
# =============================================================================



# =============================================================================
# VENDOR LOOKUP
# =============================================================================

lookup_vendor() {
  local mac="$1"
  local mac_up
  local oui_dash
  local vendor="Unknown"

  mac="${mac//\\/}"
  mac_up="$(printf '%s\n' "$mac" | tr '[:lower:]' '[:upper:]')"
  oui_dash="$(printf '%s\n' "$mac_up" | cut -d: -f1-3 | tr ':' '-')"

  if command -v oui-lookup >/dev/null 2>&1; then
    vendor="$(oui-lookup "$mac" 2>/dev/null | head -n 1)"
    [ -n "$vendor" ] && {
      printf '%s' "$vendor"
      return 0
    }
  fi

  if [ -f /usr/share/ieee-data/oui.txt ]; then
    vendor="$(grep -F -i -m 1 "$oui_dash" /usr/share/ieee-data/oui.txt | sed 's/^.*)[[:space:]]*//')"

    [ -n "$vendor" ] && {
      printf '%s' "$vendor"
      return 0
    }
  fi

  printf 'Unknown'
}

# VENDOR LOOKUP ENDS HERE
# =============================================================================



# =============================================================================
# BASIC AP SCAN
# =============================================================================

scan_access_points_basic() {
  [ -n "${WIFI_IFACE:-}" ] || pick_wireless_iface || return 1
  need_cmd iwlist || return 1

  info "Scanning nearby Wi-Fi APs with iwlist..."
  warn "You may need sudo for this to work correctly."

  sudo iwlist "$WIFI_IFACE" scanning 2>/dev/null | awk -v ch_filter="${CHANNEL_FILTER:-}" '
    function print_cell() {
      if (cell_seen == 0) return
      if (ch_filter != "" && channel != ch_filter) return

      print "----------------------------------------"

      if (essid != "")   print "ESSID: " essid
      if (addr != "")    print "Address: " addr
      if (channel != "") print "Channel: " channel
      if (quality != "") print quality
      if (enc != "")     print enc
    }

    /^ *Cell / {
      print_cell()

      cell_seen=1
      essid=""
      addr=""
      channel=""
      quality=""
      enc=""

      line=$0
      sub(/^.*Address: /, "", line)
      addr=line
      next
    }

    /ESSID:/ {
      essid=$0
      sub(/^.*ESSID:/, "", essid)
      gsub(/^"/, "", essid)
      gsub(/"$/, "", essid)
      next
    }

    /Channel:/ {
      channel=$0
      sub(/^.*Channel:/, "", channel)
      next
    }

    /Quality=/ {
      quality=$0
      next
    }

    /Encryption key:/ {
      enc=$0
      next
    }

    END {
      print_cell()
    }
  '
}

# BASIC AP SCAN ENDS HERE
# =============================================================================



# =============================================================================
# DETAILED AP DATA COLLECTION
# =============================================================================

collect_ap_data() {
  [ -n "${WIFI_IFACE:-}" ] || pick_wireless_iface || return 1
  need_cmd nmcli || return 1

  nmcli -e no -t -f BSSID,CHAN,SECURITY,SSID dev wifi list ifname "$WIFI_IFACE" 2>/dev/null | \
  awk -F: -v ch_filter="${CHANNEL_FILTER:-}" '
    {
      if (NF < 8) next

      bssid=$1 ":" $2 ":" $3 ":" $4 ":" $5 ":" $6
      chan=$7
      sec=$8
      ssid=""

      for (i=9; i<=NF; i++) {
        ssid = ssid $i
        if (i < NF) ssid = ssid ":"
      }

      if (ch_filter != "" && chan != ch_filter) next

      printf "%s|%s|%s|%s\n", bssid, chan, sec, ssid
    }
  '
}

show_ap_inventory_table() {
  local bssid
  local chan
  local sec
  local ssid
  local vendor
  local found=0

  if ! command -v nmcli >/dev/null 2>&1; then
    warn "nmcli not found. Install network-manager for detailed AP inventory."
    return 1
  fi

  [ -n "${WIFI_IFACE:-}" ] || pick_wireless_iface || return 1

  printf "\n"
  printf "Interface      : %s\n" "${WIFI_IFACE:-<none>}"
  printf "Channel Filter : %s\n\n" "${CHANNEL_FILTER:-none}"

  printf "%-20s %-8s %-18s %-24s %s\n" "BSSID" "CHAN" "ENCRYPTION" "VENDOR" "ESSID"
  printf "%-20s %-8s %-18s %-24s %s\n" "--------------------" "--------" "------------------" "------------------------" "------------------------------"

  while IFS='|' read -r bssid chan sec ssid; do
    [ -z "$bssid" ] && continue

    found=1
    vendor="$(lookup_vendor "$bssid")"

    [ -z "$chan" ] && chan="?"
    [ -z "$sec" ] && sec="OPEN"
    [ -z "$ssid" ] && ssid="<hidden>"

    printf "%-20s %-8s %-18s %-24.24s %s\n" "$bssid" "$chan" "$sec" "$vendor" "$ssid"
  done < <(collect_ap_data)

  [ "$found" -eq 1 ] || warn "No AP data found."
}

# DETAILED AP DATA COLLECTION ENDS HERE
# =============================================================================



# =============================================================================
# LOGGING FUNCTIONS
# =============================================================================

log_ap_inventory() {
  local ts
  local txt_file
  local csv_file
  local html_file
  local temp_data
  local bssid
  local chan
  local sec
  local ssid
  local vendor
  local found=0
  local now

  if ! command -v nmcli >/dev/null 2>&1; then
    warn "nmcli not found. Install network-manager for logging detailed AP inventory."
    return 1
  fi

  [ -n "${WIFI_IFACE:-}" ] || pick_wireless_iface || return 1
  ensure_log_dir || return 1

  temp_data="$(mktemp)" || {
    err "Could not create temporary file."
    return 1
  }

  info "Collecting AP data..."
  if ! collect_ap_data > "$temp_data"; then
    err "Failed to collect AP data."
    rm -f "$temp_data"
    return 1
  fi

  if [ ! -s "$temp_data" ]; then
    warn "No AP data found for the selected interface/filter."
    rm -f "$temp_data"
    return 1
  fi

  ts="$(date +%Y%m%d_%H%M%S)"
  now="$(date)"

  txt_file="$LOG_DIR/wifi_inventory_${ts}.txt"
  csv_file="$LOG_DIR/wifi_inventory_${ts}.csv"
  html_file="$LOG_DIR/wifi_inventory_${ts}.html"

  info "Writing TXT log..."
  {
    printf 'Wi-Fi Inventory Log\n'
    printf 'Timestamp: %s\n' "$now"
    printf 'Interface: %s\n' "$WIFI_IFACE"
    printf 'Channel Filter: %s\n\n' "${CHANNEL_FILTER:-none}"

    printf "%-20s %-8s %-18s %-24s %s\n" "BSSID" "CHAN" "ENCRYPTION" "VENDOR" "ESSID"
    printf "%-20s %-8s %-18s %-24s %s\n" "--------------------" "--------" "------------------" "------------------------" "------------------------------"
  } > "$txt_file" || {
    err "Failed to write TXT log."
    rm -f "$temp_data"
    return 1
  }

  info "Writing CSV log..."
  printf 'timestamp,interface,channel_filter,bssid,channel,encryption,vendor,essid\n' > "$csv_file" || {
    err "Failed to write CSV log."
    rm -f "$temp_data"
    return 1
  }

  info "Writing HTML log..."
  cat > "$html_file" <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <title>Wi-Fi Inventory Log</title>
  <style>
    body { font-family: Arial, sans-serif; background: #111; color: #eee; padding: 20px; }
    h1, p { margin: 0 0 12px 0; }
    table { border-collapse: collapse; width: 100%; background: #1b1b1b; }
    th, td { border: 1px solid #444; padding: 8px; text-align: left; }
    th { background: #222; }
    tr:nth-child(even) { background: #161616; }
    code { color: #8fd3ff; }
  </style>
</head>
<body>
  <h1>Wi-Fi Inventory Log</h1>
  <p><strong>Timestamp:</strong> $(html_escape "$now")</p>
  <p><strong>Interface:</strong> <code>$(html_escape "$WIFI_IFACE")</code></p>
  <p><strong>Channel Filter:</strong> $(html_escape "${CHANNEL_FILTER:-none}")</p>
  <table>
    <thead>
      <tr>
        <th>BSSID</th>
        <th>Channel</th>
        <th>Encryption</th>
        <th>Vendor</th>
        <th>ESSID</th>
      </tr>
    </thead>
    <tbody>
EOF

  while IFS='|' read -r bssid chan sec ssid; do
    [ -z "$bssid" ] && continue

    found=1
    vendor="$(lookup_vendor "$bssid")"

    [ -z "$chan" ] && chan="?"
    [ -z "$sec" ] && sec="OPEN"
    [ -z "$ssid" ] && ssid="<hidden>"

    printf "%-20s %-8s %-18s %-24.24s %s\n" \
      "$bssid" "$chan" "$sec" "$vendor" "$ssid" >> "$txt_file"

    printf '%s,%s,%s,%s,%s,%s,%s,%s\n' \
      "$(csv_escape "$now")" \
      "$(csv_escape "$WIFI_IFACE")" \
      "$(csv_escape "${CHANNEL_FILTER:-none}")" \
      "$(csv_escape "$bssid")" \
      "$(csv_escape "$chan")" \
      "$(csv_escape "$sec")" \
      "$(csv_escape "$vendor")" \
      "$(csv_escape "$ssid")" >> "$csv_file"

    {
      printf '      <tr>\n'
      printf '        <td>%s</td>\n' "$(html_escape "$bssid")"
      printf '        <td>%s</td>\n' "$(html_escape "$chan")"
      printf '        <td>%s</td>\n' "$(html_escape "$sec")"
      printf '        <td>%s</td>\n' "$(html_escape "$vendor")"
      printf '        <td>%s</td>\n' "$(html_escape "$ssid")"
      printf '      </tr>\n'
    } >> "$html_file"

  done < "$temp_data"

  cat >> "$html_file" <<'EOF'
    </tbody>
  </table>
</body>
</html>
EOF

  rm -f "$temp_data"

  if [ "$found" -eq 0 ]; then
    warn "No AP rows were written."
    rm -f "$txt_file" "$csv_file" "$html_file"
    return 1
  fi

  ok "Logs saved:"
  printf "  TXT : %s\n" "$txt_file"
  printf "  CSV : %s\n" "$csv_file"
  printf "  HTML: %s\n" "$html_file"

  return 0
}

# LOGGING FUNCTIONS ENDS HERE
# =============================================================================



# =============================================================================
# LOG VIEWER
# =============================================================================

get_log_files() {
  ensure_log_dir || return 1
  find "$LOG_DIR" -maxdepth 1 -type f \( -name '*.txt' -o -name '*.csv' -o -name '*.html' \) -printf '%T@ %p\n' 2>/dev/null | sort -nr | cut -d' ' -f2-
}

view_newest_log() {
  local newest
  newest="$(get_log_files | head -n 1)"

  if [ -z "${newest:-}" ]; then
    warn "No logs found."
    pause
    return 1
  fi

  case "${newest##*.}" in
    txt|csv) view_text_file "$newest" ;;
    html)
      if command -v xdg-open >/dev/null 2>&1; then
        info "Opening newest HTML log..."
        xdg-open "$newest" >/dev/null 2>&1 &
        pause
      else
        view_text_file "$newest"
      fi
      ;;
    *) view_text_file "$newest" ;;
  esac
}

show_log_counts() {
  ensure_log_dir || return 1

  local txt_count csv_count html_count total_count
  txt_count="$(find "$LOG_DIR" -maxdepth 1 -type f -name '*.txt' | wc -l)"
  csv_count="$(find "$LOG_DIR" -maxdepth 1 -type f -name '*.csv' | wc -l)"
  html_count="$(find "$LOG_DIR" -maxdepth 1 -type f -name '*.html' | wc -l)"
  total_count=$((txt_count + csv_count + html_count))

  clear
  printf "${GREEN}Log Counts${NC}\n"
  printf "=============================\n\n"
  printf "Folder: %s\n\n" "$LOG_DIR"
  printf "TXT  : %s\n" "$txt_count"
  printf "CSV  : %s\n" "$csv_count"
  printf "HTML : %s\n" "$html_count"
  printf "Total: %s\n" "$total_count"
  pause
}

show_log_folder() {
  clear
  printf "${GREEN}Log Folder${NC}\n"
  printf "=============================\n\n"
  printf "%s\n" "$LOG_DIR"
  pause
}

delete_logs_by_pattern() {
  local pattern="$1"
  local label="$2"
  ensure_log_dir || return 1

  if ! find "$LOG_DIR" -maxdepth 1 -type f -name "$pattern" | grep -q .; then
    warn "No $label logs found."
    pause
    return 1
  fi

  if confirm_action "Delete all $label logs?"; then
    find "$LOG_DIR" -maxdepth 1 -type f -name "$pattern" -delete
    ok "Deleted all $label logs."
  else
    warn "Delete canceled."
  fi
  pause
}

delete_all_logs() {
  ensure_log_dir || return 1

  if ! get_log_files | grep -q .; then
    warn "No logs found."
    pause
    return 1
  fi

  if confirm_action "Delete ALL logs"; then
    find "$LOG_DIR" -maxdepth 1 -type f \( -name '*.txt' -o -name '*.csv' -o -name '*.html' \) -delete
    ok "Deleted all logs."
  else
    warn "Delete canceled."
  fi
  pause
}

list_logs_menu() {
  ensure_log_dir || return 1

  local files=()
  local i
  local choice
  local sel
  local ext

  while true; do
    files=()

    while IFS= read -r f; do
      [ -n "$f" ] && files+=("$f")
    done < <(get_log_files)

    clear
    printf "${GREEN}Saved Logs${NC}\n"
    printf "=============================\n\n"

    if [ "${#files[@]}" -eq 0 ]; then
      warn "No logs found in $LOG_DIR"
      pause
      return 1
    fi

    i=1
    for f in "${files[@]}"; do
      printf "  %d) %s\n" "$i" "$(basename "$f")"
      i=$((i + 1))
    done

    printf "\n  B) Back\n\n"

    read -rp "Choose a log file: " choice

    case "${choice:-}" in
      [Bb]) return 0 ;;
    esac

    [[ "$choice" =~ ^[0-9]+$ ]] || {
      warn "Invalid selection."
      pause
      continue
    }

    if [ "$choice" -lt 1 ] || [ "$choice" -gt "${#files[@]}" ]; then
      warn "Selection out of range."
      pause
      continue
    fi

    sel="${files[$((choice - 1))]}"
    ext="${sel##*.}"

    log_file_actions "$sel" "$ext"
  done
}

log_file_actions() {
  local file="$1"
  local ext="$2"
  local choice

  while true; do
    clear
    printf "${GREEN}Log File Menu${NC}\n"
    printf "=============================\n\n"
    printf "File: %s\n\n" "$file"
    printf "1) View file\n"
    printf "2) Delete file\n"
    printf "3) Back\n\n"

    read -rp "Choose an option: " choice

    case "$choice" in
      1)
        case "$ext" in
          txt|csv)
            view_text_file "$file"
            ;;
          html)
            if command -v xdg-open >/dev/null 2>&1; then
              info "Opening HTML log in your default browser..."
              xdg-open "$file" >/dev/null 2>&1 &
              pause
            else
              warn "xdg-open not found. Showing raw HTML."
              view_text_file "$file"
            fi
            ;;
          *)
            warn "Unsupported file type."
            pause
            ;;
        esac
        ;;
      2)
        if confirm_action "Delete this file"; then
          rm -f "$file" && ok "Deleted: $file" || err "Failed to delete file."
        else
          warn "Delete canceled."
        fi
        pause
        return 0
        ;;
      3)
        return 0
        ;;
      *)
        warn "Invalid option."
        pause
        ;;
    esac
  done
}

log_maintenance_menu() {
  local choice

  while true; do
    clear
    printf "${GREEN}Log Maintenance${NC}\n"
    printf "=============================\n\n"
    printf "1) View logs\n"
    printf "2) View newest log\n"
    printf "3) Delete all logs\n"
    printf "4) Delete all TXT logs\n"
    printf "5) Delete all CSV logs\n"
    printf "6) Delete all HTML logs\n"
    printf "7) Show log folder\n"
    printf "8) Show log counts\n"
    printf "B) Back\n\n"

    read -rp "Choose an option: " choice

    case "${choice:-}" in
      1) list_logs_menu ;;
      2) view_newest_log ;;
      3) delete_all_logs ;;
      4) delete_logs_by_pattern '*.txt' 'TXT' ;;
      5) delete_logs_by_pattern '*.csv' 'CSV' ;;
      6) delete_logs_by_pattern '*.html' 'HTML' ;;
      7) show_log_folder ;;
      8) show_log_counts ;;
      [Bb]) return 0 ;;
      *)
        warn "Invalid option."
        pause
        ;;
    esac
  done
}

# LOG VIEWER ENDS HERE
# =============================================================================



# =============================================================================
# MANUAL COMMAND RUNNER
# =============================================================================

run_manual_command() {
  local cmd="$1"
  local mode="${2:-direct}"

  [ -n "${cmd:-}" ] || {
    warn "No command entered."
    return 1
  }

  clear
  info "Running: $cmd"
  printf "\n"

  case "$mode" in
    custom)
      bash -ic "$cmd"
      printf "\n"
      pause
      ;;
    interactive)
      eval "$cmd"
      ;;
    direct)
      eval "$cmd"
      printf "\n"
      pause
      ;;
    *)
      warn "Unknown command mode."
      pause
      return 1
      ;;
  esac
}

manual_command_runner() {
  local choice
  local cmd

  while true; do
    clear
    printf "${GREEN}Manual Command Runner${NC}\n"
    printf "=============================\n\n"
    printf "1) nano\n"
    printf "2) ifconfig\n"
    printf "3) ifconfig -a\n"
    printf "4) ip addr\n"
    printf "5) iw dev\n"
    printf "6) iwconfig\n"
    printf "7) ls -la\n"
    printf "8) pwd\n"
    printf "9) Enter custom command prompt\n"
    printf "B) Back\n\n"
    printf "Tip: you can also type a command directly at the prompt.\n\n"

    read -rp "Choose an option or type a command: " choice

    case "${choice:-}" in
      1)
        read -rp "Enter file to open with nano (blank = just nano): " cmd
        if [ -n "${cmd:-}" ]; then
          run_manual_command "nano \"$cmd\"" "interactive"
        else
          run_manual_command "nano" "interactive"
        fi
        ;;
      2) run_manual_command "ifconfig" "direct" ;;
      3) run_manual_command "ifconfig -a" "direct" ;;
      4) run_manual_command "ip addr" "direct" ;;
      5) run_manual_command "iw dev" "direct" ;;
      6) run_manual_command "iwconfig" "direct" ;;
      7) run_manual_command "ls -la" "direct" ;;
      8) run_manual_command "pwd" "direct" ;;
      9)
        read -rp "Enter custom command: " cmd
        [ -n "${cmd:-}" ] || {
          warn "No command entered."
          pause
          continue
        }
        run_manual_command "$cmd" "custom"
        ;;
      [Bb])
        return 0
        ;;
      *)
        run_manual_command "$choice" "custom"
        ;;
    esac
  done
}

# MANUAL COMMAND RUNNER ENDS HERE
# =============================================================================



# =============================================================================
# INSTALL HELP
# =============================================================================

show_install_tips() {
  cat <<'EOF'

Helpful packages for better Wi-Fi inventory output:

Debian / Kali:
  sudo apt update
  sudo apt install net-tools wireless-tools iw network-manager ieee-data

Notes:
- net-tools gives you ifconfig
- wireless-tools gives you iwlist / iwconfig
- iw gives modern wireless interface info
- network-manager gives nmcli for cleaner AP scans
- ieee-data improves MAC vendor lookup

EOF
}

# INSTALL HELP ENDS HERE
# =============================================================================



# =============================================================================
# MAIN MENU
# =============================================================================

main_menu() {
  local opt

  while true; do
    clear

    printf "${GREEN}Wi-Fi Inventory Helper${NC}\n"
    printf "=====================================\n\n"
    printf "Selected Interface : %s\n" "${WIFI_IFACE:-<none>}"
    printf "Channel Filter     : %s\n\n" "${CHANNEL_FILTER:-none}"

    printf "1) View all network interfaces\n"
    printf "2) View wireless interfaces\n"
    printf "3) Pick wireless interface\n"
    printf "4) Show current selected interface\n"
    printf "5) Set / clear channel filter\n"
    printf "6) Show current channel filter\n"
    printf "7) Basic AP scan\n"
    printf "8) Detailed AP inventory table\n"
    printf "9) Log AP inventory to TXT / CSV / HTML\n"
    printf "10) Log maintenance\n"
    printf "11) Manual command runner\n"
    printf "12) Show package install tips\n"
    printf "0) Exit\n\n"

    read -rp "Choose an option: " opt

    case "$opt" in
      1)
        clear
        list_all_interfaces
        pause
        ;;
      2)
        clear
        list_wireless_interfaces
        pause
        ;;
      3)
        clear
        pick_wireless_iface || warn "No interface selected."
        pause
        ;;
      4)
        clear
        show_selected_iface
        pause
        ;;
      5)
        clear
        set_channel_filter || warn "Channel filter unchanged."
        pause
        ;;
      6)
        clear
        show_channel_filter
        pause
        ;;
      7)
        clear
        scan_access_points_basic || warn "Basic scan stopped or failed."
        pause
        ;;
      8)
        clear
        show_ap_inventory_table || warn "Detailed inventory stopped or failed."
        pause
        ;;
      9)
        clear
        log_ap_inventory || warn "Log creation stopped or failed."
        pause
        ;;
      10)
        log_maintenance_menu
        ;;
      11)
        manual_command_runner
        ;;
      12)
        clear
        show_install_tips
        pause
        ;;
      0)
        ok "Goodbye."
        exit 0
        ;;
      *)
        warn "Invalid option."
        pause
        ;;
    esac
  done
}

# MAIN MENU ENDS HERE
# =============================================================================



# =============================================================================
# SCRIPT START
# =============================================================================

main_menu

# SCRIPT START ENDS HERE
# =============================================================================
