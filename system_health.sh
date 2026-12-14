#!/usr/bin/env bash
# Collect a snapshot of this machine and append it to a log file.
set -euo pipefail
export LC_ALL=C

disk_warn=80
mem_warn=85
cpu_warn=90
disk_critical=95
mem_critical=95
cpu_critical=98
log_file="health_log.txt"
log_max_bytes=1048576
json=0

usage() {
  cat <<'EOF'
Usage: system_health.sh [options]

Collect CPU, memory, disk, load average, and the top 5 processes by memory.
Append one timestamped entry to the log file.

Options:
  --cpu PERCENT     Warn when CPU usage is at or above this value (default 90).
  --mem PERCENT     Warn when memory usage is at or above this value (default 85).
  --disk PERCENT    Warn when a real filesystem is at or above this value (default 80).
  --log-file PATH   Log file to append to (default health_log.txt).
  --json            Print one JSON object instead of the text report.
  --help            Show this help.

Exit codes:
  0  healthy
  1  warning: a usage flag was crossed
  2  critical: disk or memory is at or above 95%, or CPU is at or above 98%

Critical levels stay above the warning flags. If a warning flag is set higher
than its critical level, that flag becomes the critical level.

Virtual filesystems such as tmpfs are reported and are not checked against the
disk threshold. The log rotates to PATH.1 once it reaches 1 MiB.
EOF
}

json_escape() {
  local value=$1
  value=${value//\\/\\\\}
  value=${value//\"/\\\"}
  value=${value//$'\n'/\\n}
  value=${value//$'\r'/\\r}
  value=${value//$'\t'/\\t}
  printf '%s' "$value"
}

require_percent() {
  local name=$1 value=$2
  if [[ ! "$value" =~ ^[0-9]+$ ]] || (( value < 0 || value > 100 )); then
    echo "system_health.sh: $name must be a whole number from 0 to 100" >&2
    exit 2
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --help | -h)
      usage
      exit 0
      ;;
    --json)
      json=1
      shift
      ;;
    --cpu | --mem | --disk | --log-file)
      if [[ $# -lt 2 ]]; then
        echo "system_health.sh: $1 needs a value" >&2
        exit 2
      fi
      case "$1" in
        --cpu) cpu_warn=$2 ;;
        --mem) mem_warn=$2 ;;
        --disk) disk_warn=$2 ;;
        --log-file) log_file=$2 ;;
      esac
      shift 2
      ;;
    *)
      echo "system_health.sh: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

require_percent "--cpu" "$cpu_warn"
require_percent "--mem" "$mem_warn"
require_percent "--disk" "$disk_warn"

if (( cpu_warn > cpu_critical )); then
  cpu_critical=$cpu_warn
fi
if (( mem_warn > mem_critical )); then
  mem_critical=$mem_warn
fi
if (( disk_warn > disk_critical )); then
  disk_critical=$disk_warn
fi

read_cpu() {
  local user nice system idle iowait irq softirq steal
  read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat
  cpu_idle=$idle
  cpu_total=$((user + nice + system + idle + iowait + irq + softirq + steal))
}

read_cpu
idle_start=$cpu_idle
total_start=$cpu_total
sleep 1
read_cpu
idle_delta=$((cpu_idle - idle_start))
total_delta=$((cpu_total - total_start))
if (( total_delta <= 0 )); then
  cpu_pct=0
else
  cpu_pct=$((100 * (total_delta - idle_delta) / total_delta))
fi

mem_total_kb=$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo)
mem_available_kb=$(awk '/^MemAvailable:/ { print $2 }' /proc/meminfo)
mem_pct=$((100 * (mem_total_kb - mem_available_kb) / mem_total_kb))

read -r load1 load5 load15 _ < /proc/loadavg

mapfile -t disk_rows < <(
  df --output=source,fstype,pcent,target | awk 'NR > 1 {
    pct = $3
    gsub(/%/, "", pct)
    src = $1
    fst = $2
    $1 = ""
    $2 = ""
    $3 = ""
    sub(/^[[:space:]]+/, "")
    printf "%s\t%s\t%s\t%s\n", src, fst, pct, $0
  }'
)

mapfile -t process_rows < <(ps -eo pid,comm,%mem,%cpu --sort=-%mem --no-headers | awk 'NR <= 5 { printf "%s\t%s\t%s\t%s\n", $1, $2, $3, $4 }')

status=0
alert_levels=()
alert_messages=()

add_alert() {
  local level=$1 message=$2
  alert_levels+=("$level")
  alert_messages+=("$message")
  if [[ "$level" == "critical" ]]; then
    status=2
  elif (( status < 1 )); then
    status=1
  fi
}

if (( cpu_pct >= cpu_critical )); then
  add_alert critical "cpu is ${cpu_pct}% (critical at ${cpu_critical}%)"
elif (( cpu_pct >= cpu_warn )); then
  add_alert warning "cpu is ${cpu_pct}% (warning at ${cpu_warn}%)"
fi

if (( mem_pct >= mem_critical )); then
  add_alert critical "memory is ${mem_pct}% (critical at ${mem_critical}%)"
elif (( mem_pct >= mem_warn )); then
  add_alert warning "memory is ${mem_pct}% (warning at ${mem_warn}%)"
fi

is_virtual_fstype() {
  case "$1" in
    tmpfs | devtmpfs | overlay | squashfs | efivarfs | proc | sysfs | cgroup | cgroup2 | autofs | bpf | tracefs | debugfs | securityfs | pstore | configfs | nsfs | ramfs | fusectl)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

for row in "${disk_rows[@]}"; do
  IFS=$'\t' read -r source fstype pct mount <<<"$row"
  if is_virtual_fstype "$fstype"; then
    continue
  fi
  if (( pct >= disk_critical )); then
    add_alert critical "disk ${mount} is ${pct}% (critical at ${disk_critical}%)"
  elif (( pct >= disk_warn )); then
    add_alert warning "disk ${mount} is ${pct}% (warning at ${disk_warn}%)"
  fi
done

timestamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)

if (( json == 1 )); then
  case "$status" in
    2) status_name=critical ;;
    1) status_name=warning ;;
    *) status_name=ok ;;
  esac

  disk_json=""
  for row in "${disk_rows[@]}"; do
    IFS=$'\t' read -r source fstype pct mount <<<"$row"
    if [[ -n "$disk_json" ]]; then
      disk_json+=","
    fi
    disk_json+="{\"source\":\"$(json_escape "$source")\",\"fstype\":\"$(json_escape "$fstype")\",\"percent\":${pct},\"mount\":\"$(json_escape "$mount")\"}"
  done

  process_json=""
  for row in "${process_rows[@]}"; do
    IFS=$'\t' read -r pid command mem_percent cpu_percent <<<"$row"
    if [[ -n "$process_json" ]]; then
      process_json+=","
    fi
    process_json+="{\"pid\":${pid},\"command\":\"$(json_escape "$command")\",\"mem_percent\":${mem_percent},\"cpu_percent\":${cpu_percent}}"
  done

  alert_json=""
  for index in "${!alert_messages[@]}"; do
    if [[ -n "$alert_json" ]]; then
      alert_json+=","
    fi
    alert_json+="{\"level\":\"${alert_levels[$index]}\",\"message\":\"$(json_escape "${alert_messages[$index]}")\"}"
  done

  report=$(
    printf '{"timestamp":"%s","status":"%s","cpu_percent":%s,"memory_percent":%s,"load":{"1m":%s,"5m":%s,"15m":%s},"disks":[%s],"top_memory":[%s],"alerts":[%s]}\n' \
      "$timestamp" \
      "$status_name" \
      "$cpu_pct" \
      "$mem_pct" \
      "$load1" \
      "$load5" \
      "$load15" \
      "$disk_json" \
      "$process_json" \
      "$alert_json"
  )
else
  report="${timestamp} cpu=${cpu_pct}% memory=${mem_pct}% load=${load1} ${load5} ${load15}"$'\n'
  report+="disks:"$'\n'
  for row in "${disk_rows[@]}"; do
    IFS=$'\t' read -r source fstype pct mount <<<"$row"
    report+="  ${mount} ${fstype} ${pct}% (${source})"$'\n'
  done
  report+="top memory:"$'\n'
  for row in "${process_rows[@]}"; do
    IFS=$'\t' read -r pid command mem_percent cpu_percent <<<"$row"
    report+="  ${pid} ${command} mem=${mem_percent}% cpu=${cpu_percent}%"$'\n'
  done
  for index in "${!alert_messages[@]}"; do
    if [[ "${alert_levels[$index]}" == "critical" ]]; then
      report+="[CRITICAL] ${alert_messages[$index]}"$'\n'
    else
      report+="[WARNING] ${alert_messages[$index]}"$'\n'
    fi
  done
fi

mkdir -p "$(dirname -- "$log_file")"
if [[ -f "$log_file" ]]; then
  log_size=$(stat -c %s "$log_file")
  if (( log_size >= log_max_bytes )); then
    mv -f -- "$log_file" "${log_file}.1"
  fi
fi
printf '%s\n' "${report%$'\n'}" | tee -a "$log_file"

exit "$status"
