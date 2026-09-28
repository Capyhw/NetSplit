#!/bin/bash
# 固定协议：候选包与备份均位于目标应用同一文件系统，退出旧进程后才替换。
set -u
work="$(cd "$(dirname "$0")" && pwd -P)"
target="${1:?}"
identity="${2:?}"
parent_pid="${3:?}"
candidate="$work/NetSplit.app"
backup="$work/previous.app"
lock="$(dirname "$target")/.netsplit-install.lock"
parent_exited=0
moved_old=0
installed_new=0

[[ "$parent_pid" =~ ^[0-9]+$ && "$target" == /*.app ]] || exit 2
[[ "$(dirname "$work")" == "$(dirname "$target")" && "$(basename "$work")" == .netsplit-update-* ]] || exit 2

report_failure() {
  local message="$1"
  # 不覆盖备份；恢复失败时保留整个工作目录供恢复。
  if [[ "$moved_old" == 1 ]]; then
    if [[ "$installed_new" == 1 ]]; then
      /bin/mv "$target" "$work/failed.app" || return 1
    fi
    /bin/mv "$backup" "$target" || return 1
  fi
  printf '%s\n' "$message" > "$work/failure"
  /bin/rmdir "$lock" 2>/dev/null || true
  if [[ "$parent_exited" == 1 ]]; then
    /usr/bin/open "$target" || true
    /usr/bin/osascript -e 'display alert "网卡分流更新未完成" message "已尝试恢复原版本。请重新打开应用后重试；安装备份保留在应用旁的隐藏 .netsplit-update 目录中。" as warning' >/dev/null 2>&1 || true
  fi
  exit 1
}

/bin/mkdir "$lock" 2>/dev/null || { printf '%s\n' '已有更新正在安装，请稍后重试。' > "$work/failure"; exit 1; }
trap '/bin/rmdir "$lock" 2>/dev/null || true' EXIT
printf '%s\n' "$target" > "$work/target-path.txt"
: > "$work/ready"

for ((i=0; i<120; i++)); do
  /bin/kill -0 "$parent_pid" 2>/dev/null || { parent_exited=1; break; }
  /bin/sleep 0.5
done
[[ "$parent_exited" == 1 ]] || report_failure '应用尚未退出，更新已取消。'
[[ "$(/usr/bin/stat -f '%d:%i:%m' "$target" 2>/dev/null)" == "$identity" ]] || report_failure '安装位置已被其他程序修改，更新已停止。'

/bin/mv "$target" "$backup" || report_failure '无法备份原应用。'
moved_old=1
/bin/mv "$candidate" "$target" || report_failure '无法安装新版应用。'
installed_new=1
/usr/bin/open "$target" --args --netsplit-update-finish "$work" || report_failure '新版应用无法启动。'
# 备份由新版成功创建窗口后清理；若启动失败，备份仍可恢复。
exit 0
