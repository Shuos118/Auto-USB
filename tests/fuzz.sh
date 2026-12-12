#!/bin/sh
# 脏配置 / 非法输入健壮性测试
ROOT=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$ROOT/.." && pwd)
WORK=$ROOT/.work-fuzz
MOD=$WORK/mod
STATE=$WORK/state
UDC=$WORK/udc
GAD=$WORK/gadget
STUB=$WORK/stub
LOGF=$WORK/calls.log

rm -rf "$WORK"
mkdir -p "$MOD/bin" "$MOD/config" "$STATE" "$UDC/g1" "$GAD/g1/configs/b.1" "$STUB"
cp "$SRC/bin/autousb.sh" "$SRC/bin/autousbctl" "$MOD/bin/"
cp "$SRC/module.prop" "$MOD/module.prop"
chmod 0755 "$MOD/bin/autousbctl"
echo configured > "$UDC/g1/state"

cat > "$STUB/getprop" <<'EOF'
#!/bin/sh
case "$1" in
  sys.usb.state) echo "mtp,adb" ;;
  ro.adb.secure) echo 1 ;;
  *) echo "" ;;
esac
EOF
cat > "$STUB/settings" <<'EOF'
#!/bin/sh
exit 0
EOF
cat > "$STUB/svc" <<'EOF'
#!/bin/sh
echo "svc $*" >> "$LOGF"
EOF
chmod 0755 "$STUB"/*

export LOGF MODDIR=$MOD AUTOUSB_STATE_DIR=$STATE UDC_ROOT=$UDC GADGET_ROOT=$GAD PATH="$STUB:$PATH"

fail=0
ok() { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fail=$((fail+1)); }

echo "== 脏配置 =="
{
  printf 'ENABLED=1\r\n'
  printf 'ON_CONNECT=mtp,adb\r\n'
  printf '# comment with = sign\n'
  printf 'LOCK_ENABLED=0\n'
  printf 'LOCK_PROFILE=`reboot`\n'
  printf 'POLL_INTERVAL=$(reboot)\n'
  printf 'LOG_LEVEL=zzz\n'
  printf 'DEBOUNCE=-5\n'
  printf 'ON_DISCONNECT=bogus\n'
  printf 'VENDOR_MODE=;rm -rf /\n'
  printf 'NO_EQUALS_LINE\n'
  printf 'ENABLED=0\n'
  printf 'ENABLED=1\n'
} > "$MOD/config/autousb.conf"

OUT=$(sh "$MOD/bin/autousbctl" state 2>"$WORK/err.txt")
rc=$?
[ "$rc" -eq 0 ] && ok "脏配置 state 退出 0" || bad "脏配置 state 退出 $rc"
[ -s "$WORK/err.txt" ] && { bad "有 stderr 输出"; cat "$WORK/err.txt"; } || ok "没有 stderr 噪音"
printf '%s\n' "$OUT" | tr ';' '\n' | grep -q '^enabled=1$' && ok "重复键取最后一次" || bad "重复键处理不对"
printf '%s\n' "$OUT" | tr ';' '\n' | grep -q '^on_connect=mtp,adb$' && ok "CRLF 被正确剥掉" || bad "CRLF 没处理"
printf '%s\n' "$OUT" | tr ';' '\n' | grep -q '^lock=0$' && ok "非法 LOCK_ENABLED 回落" || bad "LOCK_ENABLED 没回落"

echo "== 危险值不生效 =="
P=$(sh "$MOD/bin/autousbctl" get LOCK_PROFILE 2>/dev/null)
[ "$P" = "none" ] && ok "反引号值被丢弃，回落默认 none" || bad "LOCK_PROFILE=$P"
V=$(sh "$MOD/bin/autousbctl" get VENDOR_MODE 2>/dev/null)
[ "$V" = "auto" ] && ok "VENDOR_MODE 回落 auto" || bad "VENDOR_MODE=$V"

echo "== cfg_set 拒绝特殊字符 =="
sh "$MOD/bin/autousbctl" set ON_CONNECT 'mtp|reboot' >/dev/null 2>&1
[ $? -eq 2 ] && ok "拒绝 | 值" || bad "没有拒绝 | 值"
sh "$MOD/bin/autousbctl" set ON_CONNECT 'a b' >/dev/null 2>&1
[ $? -eq 2 ] && ok "拒绝空格值" || bad "没有拒绝空格值"
grep -q 'mtp|reboot' "$MOD/config/autousb.conf" && bad "危险值被写进配置" || ok "配置没有被污染"
sh "$MOD/bin/autousbctl" set ON_CONNECT 'mtp,adb' >/dev/null 2>&1
[ $? -eq 0 ] && ok "正常值可写" || bad "正常值写不了"

echo "== 空/缺失配置 =="
: > "$MOD/config/autousb.conf"
sh "$MOD/bin/autousbctl" state >/dev/null 2>&1 && ok "空配置可用" || bad "空配置崩了"
mv "$MOD/config/autousb.conf" "$MOD/config/autousb.conf.bak"
sh "$MOD/bin/autousbctl" state >/dev/null 2>&1 && ok "无配置可用" || bad "无配置崩了"
mv "$MOD/config/autousb.conf.bak" "$MOD/config/autousb.conf"

echo "== 缺模块目录 =="
OUT=$(MODDIR=/nonexistent AUTOUSB_STATE_DIR=$STATE sh "$MOD/bin/autousbctl" state 2>&1)
printf '%s' "$OUT" | grep -q 'NO_LIB' && ok "缺库时给出明确错误" || bad "缺库时报错不明确"

rm -rf "$WORK"
echo
[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "$fail FAILED"
exit $fail
