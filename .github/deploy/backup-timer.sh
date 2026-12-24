# Sourced by deploy-production.sh: preserves, pauses and restores the
# waynode-backup timer around a deployment transaction.
# Requires transaction_dir, backup_timer_state_captured and die from the caller.

capture_backup_timer_state() {
  local state_dir="$transaction_dir/systemd" unit path state
  state=$(systemctl is-active waynode-backup.service 2>/dev/null || true)
  case "$state" in
    active|activating|reloading|deactivating)
      die "Waynode backup service is active; retry the deployment after it finishes." ;;
  esac
  install -d -m 700 "$state_dir"
  for unit in waynode-backup.service waynode-backup.timer; do
    path="/etc/systemd/system/$unit"
    if [[ -e "$path" || -L "$path" ]]; then
      cp -a "$path" "$state_dir/$unit"
    fi
  done
  state=$(systemctl is-enabled waynode-backup.timer 2>/dev/null || true)
  printf '%s\n' "${state:-disabled}" >"$state_dir/timer.enabled"
  state=$(systemctl is-active waynode-backup.timer 2>/dev/null || true)
  printf '%s\n' "${state:-inactive}" >"$state_dir/timer.active"
  backup_timer_state_captured=1
}

quiesce_backup_timer() {
  systemctl disable --now waynode-backup.timer >/dev/null 2>&1 || true
  systemctl stop waynode-backup.service >/dev/null 2>&1 || true
  ! systemctl is-active --quiet waynode-backup.timer \
    && ! systemctl is-active --quiet waynode-backup.service \
    && ! systemctl is-enabled --quiet waynode-backup.timer
}

restore_backup_timer_state() {
  local state_dir="$transaction_dir/systemd" unit active enabled
  [[ $backup_timer_state_captured == 1 ]] || return 0
  quiesce_backup_timer || return 1
  for unit in waynode-backup.service waynode-backup.timer; do
    rm -f "/etc/systemd/system/$unit"
    if [[ -e "$state_dir/$unit" || -L "$state_dir/$unit" ]]; then
      cp -a "$state_dir/$unit" "/etc/systemd/system/$unit"
    fi
  done
  systemctl daemon-reload
  enabled=$(<"$state_dir/timer.enabled")
  active=$(<"$state_dir/timer.active")
  case "$enabled" in
    enabled) systemctl enable waynode-backup.timer >/dev/null ;;
    enabled-runtime) systemctl enable --runtime waynode-backup.timer >/dev/null ;;
  esac
  [[ "$active" != active ]] || systemctl start waynode-backup.timer
}
