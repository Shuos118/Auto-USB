#!/bin/sh
# 脚本逻辑回归：不需要真机，验证 state/配置/组合解析/启停
ROOT=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$ROOT/.." && pwd)
WORK=$ROOT/.work
MOD=$WORK/mod
STATE=$WORK/state
UDC=$WORK/udc
GAD=$WORK/gadget
STUB=$WORK/stub
LOGF=$WORK/calls.log

rm -rf "$WORK"
mkdir -p "$MOD/bin" "$MOD/config" "$STATE" "$UDC/g1" "$GAD/g1/configs/b.1" "$STUB"

cp "$SRC/bin/autousb.sh" "$SRC/bin/autousbctl" "$SRC/bin/autousbd.sh" "$MOD/bin/"
cp "$SRC/module.prop" "$MOD/module.prop"
cp "$SRC/config/autousb.conf" "$MOD/config/autousb.conf"
chmod 0755 "$MOD/bin/autousbctl" "$MOD/bin/autousbd.sh"

echo configured > "$UDC/g1/state"
: > "$GAD/g1/configs/b.1/mtp"
: > "$GAD/g1/configs/b.1/adb"

cat > "$STUB/getprop" <<'EOF'
#!/bin/sh
case "$1" in
  sys.boot_completed) echo 1 ;;
  ro.adb.secure) echo 1 ;;
  vendor.usb.config) echo "mtp,adb" ;;
  sys.usb.state) echo "mtp,adb" ;;
  sys.autousb.active) echo "${MOCK_ACTIVE:-}" ;;
  *) echo "" ;;
esac
EOF
cat > "$STUB/setprop" <<'EOF'
#!/bin/sh
echo "setprop $1=$2" >> "$LOGF"
EOF
cat > "$STUB/settings" <<'EOF'
#!/bin/sh
echo "settings $*" >> "$LOGF"
EOF
cat > "$STUB/svc" <<'EOF'
#!/bin/sh
echo "svc $*" >> "$LOGF"
EOF
chmod 0755 "$STUB"/*

export LOGF MODDIR=$MOD AUTOUSB_STATE_DIR=$STATE UDC_ROOT=$UDC GADGET_ROOT=$GAD PATH="$STUB:$PATH"

run() { sh "$MOD/bin/autousbctl" "$@"; }

fail=0
check() {  # check NAME EXPECTED ACTUAL
  if [ "$2" = "$3" ]; then
    echo "  ok   $1"
  else
    echo "  FAIL $1: expected [$2] got [$3]"
    fail=$((fail+1))
  fi
}

echo "== 默认状态 =="
. "$MOD/bin/autousb.sh"
cfg_load
OUT=$(run state)
val() { printf '%s\n' "$OUT" | tr ';' '\n' | sed -n "s/^$1=//p"; }
check "enabled" 1 "$(val enabled)"
check "lock" 1 "$(val lock)"
check "profile" none "$(val profile)"
check "usb" configured "$(val usb)"
check "functions" "adb,mtp" "$(norm "$(val functions)")"
check "daemon" 0 "$(val daemon)"
check "version" "$(sed -n 's/^version=//p' "$MOD/module.prop")" "$(val version)"

echo "== 函数单测 =="
. "$MOD/bin/autousb.sh"
cfg_load
check "norm 排序" "adb,mtp" "$(norm 'mtp,adb')"
check "norm 去 none" "mtp" "$(norm 'none,mtp')"
check "resolve mtp (ADB_ON_CONNECT=1)" "mtp,adb" "$(resolve_target mtp)"
check "resolve 空 -> adb" "adb" "$(resolve_target '')"
ADB_ON_CONNECT=keep
check "resolve keep 保留 adb" "ptp,adb" "$(resolve_target 'ptp,adb')"
check "resolve keep 不追加" "ptp" "$(resolve_target 'ptp')"
ADB_ON_CONNECT=0
check "resolve 0 去掉 adb" "ptp" "$(resolve_target 'ptp,adb')"
ADB_ON_CONNECT=1

echo "== 写配置 =="
run set POLL_INTERVAL 3 >/dev/null
check "cfg_set 更新" 3 "$(run get POLL_INTERVAL)"
check "配置文件唯一行" 1 "$(grep -c '^POLL_INTERVAL=3$' "$MOD/config/autousb.conf")"
run set ON_CONNECT "mtp,rndis" >/dev/null
check "带逗号的值" "mtp,rndis" "$(run get ON_CONNECT)"
check "注释行保留" 1 "$(grep -c '^# autousb.conf' "$MOD/config/autousb.conf")"
run set ON_CONNECT mtp >/dev/null

echo "== 锁定 / 自动 =="
run lock on ptp >/dev/null
OUT=$(run state)
check "lock on" 1 "$(val lock)"
check "lock profile" ptp "$(val profile)"
check "lock 同步 on_connect" ptp "$(val on_connect)"
run auto >/dev/null
OUT=$(run state)
check "auto" 0 "$(val lock)"
check "auto 保留模式" ptp "$(val on_connect)"

echo "== 非法输入 =="
run lock on 'ptp;rm -rf /' >/dev/null 2>&1
check "非法组合被拒" 2 "$?"
run set BAD_KEY 1 >/dev/null 2>&1
check "非法 key 被拒" 2 "$?"
run get BAD_KEY >/dev/null 2>&1
check "非法 get 被拒" 2 "$?"

echo "== 启用 / 停用 =="
run off >/dev/null
OUT=$(run state)
check "off enabled" 0 "$(val enabled)"
check "off disable flag" 1 "$(val disable)"
[ -f "$MOD/disable" ] && echo "  ok   disable 文件存在" || { echo "  FAIL disable 文件不存在"; fail=$((fail+1)); }
run on >/dev/null
OUT=$(run state)
check "on enabled" 1 "$(val enabled)"
[ ! -f "$MOD/disable" ] && echo "  ok   disable 文件已删除" || { echo "  FAIL disable 文件还在"; fail=$((fail+1)); }
run stop >/dev/null

echo "== 配置损坏回落 =="
printf 'ENABLED=abc\nPOLL_INTERVAL=xx\nLOCK_ENABLED=9\nON_CONNECT=\n' > "$MOD/config/autousb.conf"
OUT=$(run state)
check "坏配置 cfg_load 不崩" 1 "$(val enabled)"

rm -rf "$WORK"
echo
if [ "$fail" -eq 0 ]; then echo "ALL PASS"; else echo "$fail FAILED"; fi
exit $fail
