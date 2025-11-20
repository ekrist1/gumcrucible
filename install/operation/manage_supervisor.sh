#!/usr/bin/env bash
# Supervisor Management Script
# Interactive tool to manage Supervisor programs
set -euo pipefail

# Set component name for logging
export CRUCIBLE_COMPONENT="manage_supervisor"

# Load libraries
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../lib" && pwd)"
[[ -f "$LIB_DIR/progress.sh" ]] && source "$LIB_DIR/progress.sh"
[[ -f "$LIB_DIR/supervisor.sh" ]] && source "$LIB_DIR/supervisor.sh"

if ! command -v gum >/dev/null 2>&1; then
  echo "[manage-supervisor][warn] gum not found; proceeding without UI prompts" >&2
  gum() { shift || true; "$@"; }
fi

command_exists() { command -v "$1" >/dev/null 2>&1; }
need_sudo() { if [[ $EUID -ne 0 ]]; then command_exists sudo && echo sudo; fi; }

check_supervisor_installed() {
  if ! command_exists supervisorctl; then
    gum style --foreground 196 "Supervisor is not installed."
    if gum confirm "Would you like to install Supervisor now?"; then
      "$(dirname "${BASH_SOURCE[0]}")/../services/supervisor.sh"
    else
      exit 1
    fi
  fi
}

add_program_wizard() {
  gum style --foreground 45 --bold "Add New Supervisor Program"

  local name
  while [[ -z "$name" ]]; do
    name=$(gum input --placeholder "worker-name" --prompt "Program Name: ") || return
    if [[ -z "$name" ]]; then gum style --foreground 196 "Name is required"; fi
  done

  local command
  while [[ -z "$command" ]]; do
    command=$(gum input --placeholder "/usr/bin/php /path/to/artisan queue:work" --prompt "Command: ") || return
    if [[ -z "$command" ]]; then gum style --foreground 196 "Command is required"; fi
  done

  local user
  user=$(gum input --placeholder "www-data" --prompt "User (default: root): " --value "www-data") || return
  if [[ -z "$user" ]]; then user="root"; fi

  local numprocs
  numprocs=$(gum input --placeholder "1" --prompt "Number of Processes: " --value "1") || return

  local logfile
  logfile=$(gum input --placeholder "/var/log/supervisor/${name}.log" --prompt "Log File: " --value "/var/log/supervisor/${name}.log") || return

  # Summary
  gum style --foreground 82 "Summary:"
  gum style --faint "Name: $name"
  gum style --faint "Command: $command"
  gum style --faint "User: $user"
  gum style --faint "Processes: $numprocs"
  gum style --faint "Log: $logfile"

  if gum confirm "Create this program?"; then
    add_supervisor_program "$name" "$command" "$user" "$numprocs" "$logfile"
    gum style --foreground 82 "Program added successfully!"
  else
    gum style --foreground 214 "Cancelled."
  fi
}

remove_program_wizard() {
  local programs
  programs=$(get_configured_programs)

  if [[ -z "$programs" ]]; then
    gum style --foreground 214 "No configured programs found."
    return
  fi

  local selected
  selected=$(echo "$programs" | gum choose --header "Select program to remove") || return

  if [[ -n "$selected" ]]; then
    if gum confirm "Are you sure you want to remove '$selected'?"; then
      remove_supervisor_program "$selected"
      gum style --foreground 82 "Program removed."
    fi
  fi
}

restart_program_wizard() {
  local programs
  programs=$(get_configured_programs)

  if [[ -z "$programs" ]]; then
    gum style --foreground 214 "No configured programs found."
    return
  fi

  local selected
  selected=$(echo "$programs" | gum choose --header "Select program to restart") || return

  if [[ -n "$selected" ]]; then
    local sudo_cmd
    sudo_cmd=$(need_sudo || true)
    gum spin --spinner line --title "Restarting $selected..." -- ${sudo_cmd:-} supervisorctl restart "${selected}:*"
    gum style --foreground 82 "Restarted."
  fi
}

view_status() {
  local sudo_cmd
  sudo_cmd=$(need_sudo || true)
  ${sudo_cmd:-} supervisorctl status
  gum input --placeholder "Press Enter to continue..." --password >/dev/null 2>&1 || true
}

view_logs_wizard() {
  local programs
  programs=$(get_configured_programs)

  if [[ -z "$programs" ]]; then
    gum style --foreground 214 "No configured programs found."
    return
  fi

  local selected
  selected=$(echo "$programs" | gum choose --header "Select program to view logs (Ctrl+C to exit)") || return

  if [[ -n "$selected" ]]; then
    local sudo_cmd
    sudo_cmd=$(need_sudo || true)
    # We use tail on the log file. We need to find it first, or just use supervisorctl tail
    # supervisorctl tail -f name (logs to stdout)
    echo "Press Ctrl+C to stop viewing logs..."
    ${sudo_cmd:-} supervisorctl tail -f "${selected}"
  fi
}

main() {
  check_supervisor_installed

  while true; do
    clear || true
    gum style --foreground 45 --bold "Supervisor Management"

    local choice
    choice=$(gum choose --header "Choose an action" \
      "List Status" \
      "Add Program" \
      "Remove Program" \
      "Restart Program" \
      "View Logs" \
      "Exit") || exit 0

    case "$choice" in
      "List Status") view_status ;;
      "Add Program") add_program_wizard ;;
      "Remove Program") remove_program_wizard ;;
      "Restart Program") restart_program_wizard ;;
      "View Logs") view_logs_wizard ;;
      "Exit") exit 0 ;;
    esac
  done
}

main "$@"
