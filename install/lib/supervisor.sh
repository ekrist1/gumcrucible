#!/usr/bin/env bash
# Supervisor management utility functions
# Provides functions to add, remove, and list Supervisor programs

# Ensure gum is available
if ! command -v gum >/dev/null 2>&1; then
  gum() { shift || true; "$@"; }
fi

command_exists() { command -v "$1" >/dev/null 2>&1; }
need_sudo() { if [[ $EUID -ne 0 ]]; then command_exists sudo && echo sudo; fi; }

# Add a new Supervisor program
# Usage: add_supervisor_program "name" "command" "user" "numprocs" "logfile" [extra_config]
add_supervisor_program() {
  local name="$1"
  local command="$2"
  local user="${3:-root}"
  local numprocs="${4:-1}"
  local logfile="${5:-/var/log/supervisor/${name}.log}"
  local extra_config="${6:-}"

  local config_file="/etc/supervisor/conf.d/${name}.conf"
  local sudo_cmd
  sudo_cmd=$(need_sudo || true)

  # Create directory for logs if it doesn't exist
  local log_dir
  log_dir=$(dirname "$logfile")
  if [[ ! -d "$log_dir" ]]; then
    ${sudo_cmd:-} mkdir -p "$log_dir"
    # Attempt to set permissions if possible, but don't fail
    ${sudo_cmd:-} chown "$user" "$log_dir" 2>/dev/null || true
  fi

  # Create configuration file
  {
    echo "[program:$name]"
    echo "process_name=%(program_name)s_%(process_num)02d"
    echo "command=$command"
    echo "autostart=true"
    echo "autorestart=true"
    echo "user=$user"
    echo "numprocs=$numprocs"
    echo "redirect_stderr=true"
    echo "stdout_logfile=$logfile"
    echo "stopwaitsecs=3600"
    if [[ -n "$extra_config" ]]; then
      echo -e "$extra_config"
    fi
  } | ${sudo_cmd:-} tee "$config_file" >/dev/null

  # Reload Supervisor
  reload_supervisor
}

# Remove a Supervisor program
# Usage: remove_supervisor_program "name"
remove_supervisor_program() {
  local name="$1"
  local config_file="/etc/supervisor/conf.d/${name}.conf"
  local sudo_cmd
  sudo_cmd=$(need_sudo || true)

  if [[ -f "$config_file" ]]; then
    # Stop the program first
    ${sudo_cmd:-} supervisorctl stop "${name}:*" >/dev/null 2>&1 || true

    # Remove config
    ${sudo_cmd:-} rm "$config_file"

    # Reload Supervisor to remove process group
    reload_supervisor
  else
    return 1
  fi
}

# Reload Supervisor configuration
reload_supervisor() {
  local sudo_cmd
  sudo_cmd=$(need_sudo || true)

  gum spin --spinner line --title "Reloading Supervisor configuration" -- bash -c "
    ${sudo_cmd:-} supervisorctl reread >/dev/null 2>&1
    ${sudo_cmd:-} supervisorctl update >/dev/null 2>&1
  "
}

# List Supervisor programs
list_supervisor_programs() {
  local sudo_cmd
  sudo_cmd=$(need_sudo || true)

  if command_exists supervisorctl; then
    ${sudo_cmd:-} supervisorctl status
  else
    echo "Supervisor is not installed or not running."
  fi
}

# Get list of configured programs (files in conf.d)
get_configured_programs() {
  local conf_dir="/etc/supervisor/conf.d"
  if [[ -d "$conf_dir" ]]; then
    find "$conf_dir" -name "*.conf" -exec basename {} .conf \;
  fi
}
