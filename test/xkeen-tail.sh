#!/bin/sh
# Замена установщика XKeen для теста: у настоящего та же последняя строка
cp "$FAKE/xkeen" "$SKYRIM_OPT/sbin/xkeen"; cp "$FAKE/xkeen" "$SKYRIM_OPT/sbin/mihomo"
set -- "$SKYRIM_OPT/sbin/xkeen"
sed -n '$p' "$0" | sed "s#exec /opt/sbin/xkeen#$1#" >"$SKYRIM_TMP/last"; exec sh "$SKYRIM_TMP/last"
exec /opt/sbin/xkeen -i
