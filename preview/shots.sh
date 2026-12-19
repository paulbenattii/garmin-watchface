#!/bin/bash
# Usage: shots.sh name:gitdir:theme[:motto] ...   Takes real simulator screenshots (demo steps/km only).
cd /work; export DISPLAY=:1; mkdir -p shots
(apt-get update && apt-get install -y imagemagick) >/dev/null 2>&1
openssl genrsa -out /tmp/k.pem 4096 2>/dev/null; openssl pkcs8 -topk8 -inform PEM -outform DER -in /tmp/k.pem -out /tmp/k.der -nocrypt
cp /root/.Garmin/ConnectIQ/Devices/fr255/simulator.json shots/ 2>/dev/null
Xvfb :1 -screen 0 1280x1024x24 & sleep 1
simulator >/tmp/sim.log 2>&1 & sleep 6
for v in "$@"; do IFS=: read -r name src theme motto <<<"$v"
  rm -rf /tmp/b; cp -r "$src" /tmp/b; cd /tmp/b
  sed -i "s#\(id=\"ColorTheme\" type=\"number\">\)[0-9]*#\1$theme#" resources/settings/settings.xml
  motto="${motto//_/ }"; [ -n "$motto" ] && sed -i "s#STOP BEING MEDIOCRE</property>#$motto</property>#" resources/settings/settings.xml
  sed -i 's#var steps = .*#var steps = 7400; var demoGoal = 10000;#; s#var stepRatio = .*#var stepRatio = clampRatio(steps.toFloat() / demoGoal.toFloat());#; s#var weeklyRunKm = getWeeklyRunKm();#var weeklyRunKm = 12.4f;#' source/FR255WatchFaceView.mc
  monkeyc -f monkey.jungle -d fr255 -o /tmp/app.prg -y /tmp/k.der -l 1 2>&1 | tee /work/shots/$name.log
  find /tmp/com.garmin.connectiq -type f -ipath "*settings*" -print -delete >>/work/shots/$name.log 2>&1
  timeout 9 monkeydo /tmp/app.prg fr255 >>/work/shots/$name.log 2>&1 &
  sleep 7; import -window root /work/shots/$name.png; wait $!; cd /work
done
find /tmp/com.garmin.connectiq > shots/tree.txt
cp /tmp/sim.log shots/; chmod -R a+rw shots; exit 0
