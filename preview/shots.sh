#!/bin/bash
# Usage: shots.sh name:gitdir:theme[:motto] ...   Takes real simulator screenshots (demo steps/km only).
cd /work; export DISPLAY=:1; mkdir -p shots
(apt-get update && apt-get install -y imagemagick) >/dev/null 2>&1
openssl genrsa -out /tmp/k.pem 4096 2>/dev/null; openssl pkcs8 -topk8 -inform PEM -outform DER -in /tmp/k.pem -out /tmp/k.der -nocrypt
cp /root/.Garmin/ConnectIQ/Devices/fr255/simulator.json shots/ 2>/dev/null
Xvfb :1 -screen 0 1280x1024x24 & sleep 1
for v in "$@"; do IFS=: read -r name src theme motto <<<"$v"
  rm -rf /tmp/b; cp -r "$src" /tmp/b; cd /tmp/b
  sed -i "s#\(id=\"ColorTheme\" type=\"number\">\)[0-9]*#\1$theme#" resources/settings/settings.xml
  motto="${motto//_/ }"; [ -n "$motto" ] && sed -i "s#STOP BEING MEDIOCRE</property>#$motto</property>#" resources/settings/settings.xml
  sed -i 's#var steps = .*#var steps = 7400; var demoGoal = 10000;#; s#var stepRatio = .*#var stepRatio = clampRatio(steps.toFloat() / demoGoal.toFloat());#; s#var walkedKm = .*#var walkedKm = 5.6f;#; s#var weeklyRunKm = getWeeklyRunKm();#var weeklyRunKm = 12.4f;#' source/FR255WatchFaceView.mc
  # Demo values so that every element is visible
  sed -i 's#clock.hour.format#(10).format#; s#clock.min.format#(8).format#; s#var hrText = "--";#var hrText = "62";#' source/FR255WatchFaceView.mc
  # Force low power at a given hour, keeping the real night rule
  [[ $name == night* ]] && sed -i 's#_isSleeping && isNight(clock.hour)#isNight(22)#' source/FR255WatchFaceView.mc
  [[ $name == dawn* ]] && sed -i 's#_isSleeping && isNight(clock.hour)#isNight(6)#' source/FR255WatchFaceView.mc
  [[ $name == day* ]] && sed -i 's#_isSleeping && isNight(clock.hour)#isNight(21)#; s#!_isSleeping#false#' source/FR255WatchFaceView.mc
  [[ $name == seven* ]] && sed -i 's#(10).format#(17).format#; s#(8).format#(11).format#' source/FR255WatchFaceView.mc
  [[ $name == wide* ]] && sed -i 's#walkedKm = 5.6f#walkedKm = 24.8f#; s#(10).format#(20).format#; s#(8).format#(48).format#' source/FR255WatchFaceView.mc
  # Comparison variant: transparent letters without smoothing
  [[ $name == point* ]] && sed -i 's#ldc.setColor(_accentColor, _bgColor)#ldc.setColor(_accentColor, Graphics.COLOR_TRANSPARENT)#; s#:width => w + 2, :height => h$#:width => w + 2, :height => h, :alphaBlending => Graphics.ALPHA_BLENDING_FULL#; s#FILTER_MODE_BILINEAR#FILTER_MODE_POINT#' source/FR255WatchFaceView.mc
  [[ $name == ita* ]] && cp resources-ita/strings/strings.xml resources/strings/strings.xml
  # Night screen alarm variants: a typed time, several alarms, Italian texts
  [[ $name == *alarm* ]] && sed -i 's#System.getDeviceSettings().alarmCount#1#' source/FR255WatchFaceView.mc && sed -i 's#id="AlarmTime" type="string">#&07:00#' resources/settings/settings.xml
  [[ $name == *many* ]] && sed -i 's#System.getDeviceSettings().alarmCount#2#' source/FR255WatchFaceView.mc
  [[ $name == *_it ]] && cp resources-ita/strings/strings.xml resources/strings/strings.xml
  # "real" variants run the untouched app code
  [[ $name == real* ]] && cp /work/new/source/*.mc source/
  monkeyc -f monkey.jungle -d fr255 -o /tmp/$name.prg -y /tmp/k.der -l 1 2>&1 | tee /work/shots/$name.log
  # A fresh simulator per variant: a second app pushed to a running one is not shown
  pkill -f simulator; rm -rf /tmp/com.garmin.connectiq; sleep 1
  simulator >>/tmp/sim.log 2>&1 & sleep 5
  timeout 20 monkeydo /tmp/$name.prg fr255 >>/work/shots/$name.log 2>&1 &
  sleep 16; import -window root /work/shots/$name.png; cd /work
done
find /tmp/com.garmin.connectiq > shots/tree.txt
cp /tmp/sim.log shots/; chmod -R a+rw shots; exit 0
