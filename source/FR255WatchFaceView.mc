import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

class FR255WatchFaceView extends WatchUi.WatchFace {
    private var _isSleeping as Boolean = false;
    private var _themeIndex as Number = 0;
    private var _showSeconds as Boolean = true;
    private var _showMotto as Boolean = true;
    private var _mottoText as String = "STOP BEING MEDIOCRE";
    private var _weeklyGoalKm as Number = 20;
    private var _nightStart as Number = 22;
    private var _nightEnd as Number = 7;
    private var _alarmTime as String = "";

    // Exact 64-color MIP palette values (channels: 00, 55, AA, FF)
    private var _bgColor as Number = Graphics.COLOR_BLACK;
    private var _fgColor as Number = Graphics.COLOR_WHITE;
    private var _mutedColor as Number = Graphics.COLOR_LT_GRAY;
    private var _accentColor as Number = 0x00AAFF;
    private var _trackColor as Number = Graphics.COLOR_DK_GRAY;
    private var _heartColor as Number = Graphics.COLOR_RED;

    private const DEFAULT_WEEKLY_GOAL_KM = 20;
    private const MAX_MOTTO_ARC_DEG = 112.0f;
    private const MOTTO_STRIP_HEIGHT = 90;
    private const BAR_SWEEP_DEG = 56;

    // The largest built-in font is enlarged: the time is drawn on a small tile, then scaled up
    private const TIME_SCALE = 1.4f;
    private const TIME_TILE_W = 104;
    private const TIME_TILE_H = 110;
    private const TIME_OFFSET_Y = 6;
    private var _timeTile as Graphics.BufferedBitmapReference?;
    private var _timeKey as String = "";

    // Accent colors, all from the 64-color MIP palette. 0-4: dark themes, 5-9: light themes.
    private const ACCENTS = [
        0x00AAFF, 0xFF5500, 0x55FF00, 0xFF55FF, 0xFFFF00,
        0x0055FF, 0xFF5500, 0x005500, 0x5500AA, 0xAA0055
    ];

    // Motto pre-rendered once per settings change (rotating letters is expensive)
    private var _mottoStrip as Graphics.BufferedBitmapReference?;
    // Localized through resources (English by default, Italian in resources-ita)
    private const DAY_IDS = [
        Rez.Strings.Day0, Rez.Strings.Day1, Rez.Strings.Day2, Rez.Strings.Day3,
        Rez.Strings.Day4, Rez.Strings.Day5, Rez.Strings.Day6
    ];

    function initialize() {
        WatchFace.initialize();
        loadSettings();
    }

    function loadSettings() as Void {
        var theme = Application.Properties.getValue("ColorTheme");
        _themeIndex = (theme instanceof Number) ? (theme as Number) : 0;

        var sec = Application.Properties.getValue("ShowSeconds");
        _showSeconds = (sec instanceof Boolean) ? (sec as Boolean) : true;

        var showMotto = Application.Properties.getValue("ShowMotto");
        _showMotto = (showMotto instanceof Boolean) ? (showMotto as Boolean) : true;

        var motto = Application.Properties.getValue("MottoText");
        if (motto instanceof String && (motto as String).length() > 0) {
            _mottoText = (motto as String).toUpper();
        } else {
            _mottoText = "STOP BEING MEDIOCRE";
        }

        var goal = Application.Properties.getValue("WeeklyGoalKm");
        _weeklyGoalKm = (goal instanceof Number && (goal as Number) > 0) ? (goal as Number) : DEFAULT_WEEKLY_GOAL_KM;

        _nightStart = readHour("NightStartHour", 22);
        _nightEnd = readHour("NightEndHour", 7);

        var alarm = Application.Properties.getValue("AlarmTime");
        _alarmTime = (alarm instanceof String) ? (alarm as String) : "";

        applyTheme();
    }

    private function readHour(key as String, fallback as Number) as Number {
        var value = Application.Properties.getValue(key);
        if (value instanceof Number && (value as Number) >= 0 && (value as Number) <= 23) {
            return value as Number;
        }
        return fallback;
    }

    // True from the start hour up to the end hour, also across midnight. Equal hours turn it off.
    private function isNight(hour as Number) as Boolean {
        if (_nightStart <= _nightEnd) {
            return hour >= _nightStart && hour < _nightEnd;
        }
        return hour >= _nightStart || hour < _nightEnd;
    }

    private function applyTheme() as Void {
        if (_themeIndex < 0 || _themeIndex >= ACCENTS.size()) {
            _themeIndex = 0;
        }
        var light = _themeIndex >= 5;
        _bgColor = light ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        _fgColor = light ? Graphics.COLOR_BLACK : Graphics.COLOR_WHITE;
        _mutedColor = light ? Graphics.COLOR_DK_GRAY : Graphics.COLOR_LT_GRAY;
        _trackColor = light ? Graphics.COLOR_LT_GRAY : Graphics.COLOR_DK_GRAY;
        _heartColor = Graphics.COLOR_RED;
        _accentColor = ACCENTS[_themeIndex];
        _mottoStrip = null;
    }

    function onEnterSleep() as Void {
        _isSleeping = true;
        WatchUi.requestUpdate();
    }

    function onExitSleep() as Void {
        _isSleeping = false;
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Dc) as Void {
        var width = dc.getWidth();
        var height = dc.getHeight();
        var cx = width / 2;
        var cy = height / 2;
        var clock = System.getClockTime();

        // At night, while not being looked at: only white alarms, time and date on black
        if (_isSleeping && isNight(clock.hour)) {
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
            dc.clear();
            drawTime(dc, cx, cy, clock, Graphics.COLOR_WHITE, Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
            drawAlarms(dc, cx, 36, Graphics.COLOR_WHITE);
            drawDateOnly(dc, cx, height - 30, Graphics.COLOR_WHITE);
            return;
        }

        dc.setColor(_bgColor, _bgColor);
        dc.clear();

        var info = ActivityMonitor.getInfo();
        var steps = (info.steps != null) ? (info.steps as Number) : 0;
        var stepGoal = (info.stepGoal != null && (info.stepGoal as Number) > 0) ? (info.stepGoal as Number) : 8000;
        var stepRatio = clampRatio(steps.toFloat() / stepGoal.toFloat());

        // Distance covered today, reported by the watch in centimeters
        var walkedKm = (info.distance != null) ? ((info.distance as Number) / 100000.0f) : 0.0f;

        var weeklyRunKm = getWeeklyRunKm();
        var runRatio = clampRatio(weeklyRunKm / _weeklyGoalKm.toFloat());

        // 1. Optional curved motto along top arc
        if (_showMotto && _mottoText.length() > 0) {
            drawMotto(dc, cx, cy);
        }

        // 2. Extra-large stacked time (hours overlapping minutes). Its opaque tile goes below the rest
        drawTime(dc, cx, cy, clock, _fgColor, _accentColor, _bgColor);

        // 3. Left progress bar (Steps) & Right progress bar (Weekly Run Km / goal), flush with bezel
        drawSideProgressBars(dc, cx, cy, (width / 2) - 4, stepRatio, runRatio, walkedKm, weeklyRunKm);

        // 4. Heart with HR inside, pulsing while the watch is being looked at
        var heartY = _showMotto ? 40 : 32;
        drawPulsingHeartHR(dc, cx, heartY, clock.sec);

        // 5. Small seconds above the date. Hidden in low power, where the screen updates once a minute
        drawBottomSecondsAndDate(dc, cx, height, clock);
    }

    private function clampRatio(val as Float) as Float {
        if (val < 0.0f) {
            return 0.0f;
        }
        if (val > 1.0f) {
            return 1.0f;
        }
        return val;
    }

    private function drawMotto(dc as Dc, cx as Number, cy as Number) as Void {
        var strip = (_mottoStrip != null) ? (_mottoStrip as Graphics.BufferedBitmapReference).get() : null;
        if (strip == null) {
            var ref = Graphics.createBufferedBitmap({:width => cx * 2, :height => MOTTO_STRIP_HEIGHT});
            _mottoStrip = ref;
            strip = ref.get();
            if (strip == null) {
                return;
            }
            renderMotto((strip as Graphics.BufferedBitmap).getDc(), cx, cy, _mottoText);
        }
        dc.drawBitmap(0, 0, strip as Graphics.BufferedBitmap);
    }

    // Draws each letter rotated, so that its baseline follows the bezel
    private function renderMotto(dc as Dc, cx as Number, cy as Number, text as String) as Void {
        dc.setColor(_bgColor, _bgColor);
        dc.clear();

        var font = Graphics.FONT_XTINY;
        var h = dc.getFontHeight(font);
        var radius = cy.toFloat() - (h / 2.0f);
        var totalWidth = dc.getTextWidthInPixels(text, font).toFloat();
        var arcDeg = Math.toDegrees(totalWidth / radius);
        var scale = (arcDeg > MAX_MOTTO_ARC_DEG) ? (MAX_MOTTO_ARC_DEG / arcDeg) : 1.0f;

        var pos = -totalWidth / 2.0f;
        for (var i = 0; i < text.length(); i++) {
            var ch = text.substring(i, i + 1) as String;
            var w = dc.getTextWidthInPixels(ch, font);
            if (w > 0 && !ch.equals(" ")) {
                var letter = Graphics.createBufferedBitmap({
                    :width => w + 2, :height => h
                }).get() as Graphics.BufferedBitmap?;
                if (letter != null) {
                    var ldc = letter.getDc();
                    // Opaque letter background: smoothing then blends with the theme, not with black
                    ldc.setColor(_accentColor, _bgColor);
                    ldc.clear();
                    ldc.drawText(1, 0, font, ch, Graphics.TEXT_JUSTIFY_LEFT);

                    // Clockwise angle from 12 o'clock to the center of this letter
                    var a = (pos + (w / 2.0f)) * scale / radius;
                    var t = new Graphics.AffineTransform();
                    t.rotate(a);
                    t.scale(scale, scale);
                    t.translate(-(w + 2) / 2.0f, -h / 2.0f);
                    dc.drawBitmap2(
                        cx + (radius * Math.sin(a)), cy - (radius * Math.cos(a)), letter,
                        {:transform => t, :filterMode => Graphics.FILTER_MODE_BILINEAR}
                    );
                }
            }
            pos += w;
        }
    }

    private function drawSideProgressBars(dc as Dc, cx as Number, cy as Number, radius as Number, stepRatio as Float, runRatio as Float, walkedKm as Float, weeklyKm as Float) as Void {
        dc.setPenWidth(8);

        // Left arc: 152 deg to 208 deg (56 deg sweep, bottom to top)
        dc.setColor(_trackColor, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(cx, cy, radius, Graphics.ARC_CLOCKWISE, 208, 152);

        // A zero sweep would make drawArc draw a full circle
        var stepSweep = (BAR_SWEEP_DEG * stepRatio).toNumber();
        if (stepSweep > 0) {
            dc.setColor(_accentColor, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(cx, cy, radius, Graphics.ARC_CLOCKWISE, 208, 208 - stepSweep);
        }

        // Right arc: 332 deg to 28 deg (56 deg sweep, bottom to top)
        dc.setColor(_trackColor, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(cx, cy, radius, Graphics.ARC_CLOCKWISE, 28, 332);

        var runSweep = (BAR_SWEEP_DEG * runRatio).toNumber();
        if (runSweep > 0) {
            dc.setColor(_accentColor, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(cx, cy, radius, Graphics.ARC_COUNTER_CLOCKWISE, 332, (332 + runSweep) % 360);
        }

        // Compact side labels + icons below
        var walkedText = walkedKm.format("%.1f") + "km";
        dc.setColor(_mutedColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(34, cy - 14, Graphics.FONT_XTINY, walkedText, Graphics.TEXT_JUSTIFY_CENTER);
        drawFootprintsIcon(dc, 34, cy + 14);

        var kmText = weeklyKm.format("%.1f") + "km";
        dc.setColor(_mutedColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText((cx * 2) - 34, cy - 14, Graphics.FONT_XTINY, kmText, Graphics.TEXT_JUSTIFY_CENTER);
        drawRunnerIcon(dc, (cx * 2) - 34, cy + 14);
    }

    private function drawFootprintsIcon(dc as Dc, ix as Number, iy as Number) as Void {
        dc.setColor(_accentColor, Graphics.COLOR_TRANSPARENT);
        dc.fillEllipse(ix - 4, iy - 2, 2, 4);
        dc.fillCircle(ix - 3, iy + 4, 2);
        dc.fillEllipse(ix + 4, iy + 1, 2, 4);
        dc.fillCircle(ix + 3, iy + 7, 2);
    }

    private function drawRunnerIcon(dc as Dc, ix as Number, iy as Number) as Void {
        dc.setColor(_accentColor, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        dc.fillCircle(ix + 2, iy - 6, 2);
        dc.drawLine(ix + 1, iy - 3, ix - 1, iy + 2);
        dc.drawLine(ix - 4, iy - 1, ix + 1, iy - 2);
        dc.drawLine(ix + 1, iy - 2, ix + 5, iy);
        dc.drawLine(ix - 1, iy + 2, ix + 3, iy + 4);
        dc.drawLine(ix + 3, iy + 4, ix + 2, iy + 8);
        dc.drawLine(ix - 1, iy + 2, ix - 5, iy + 5);
        dc.drawLine(ix - 5, iy + 5, ix - 7, iy + 7);
    }

    private function drawPulsingHeartHR(dc as Dc, cx as Number, hy as Number, sec as Number) as Void {
        var hrText = "--";
        var actInfo = Activity.getActivityInfo();
        if (actInfo != null && actInfo.currentHeartRate != null) {
            hrText = (actInfo.currentHeartRate as Number).toString();
        }

        var pulse = (sec % 2 == 0) ? 2 : 0;
        var w = 18 + pulse;
        var h = 16 + pulse;

        dc.setColor(_heartColor, Graphics.COLOR_TRANSPARENT);
        var rLobe = w / 2;
        dc.fillCircle(cx - (w / 2) + 2, hy - 3, rLobe);
        dc.fillCircle(cx + (w / 2) - 2, hy - 3, rLobe);
        var pts = [
            [cx - w + 1, hy],
            [cx + w - 1, hy],
            [cx, hy + h]
        ];
        dc.fillPolygon(pts);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, hy - 10, Graphics.FONT_XTINY, hrText, Graphics.TEXT_JUSTIFY_CENTER);
    }

    private function drawTime(dc as Dc, cx as Number, cy as Number, clock as System.ClockTime, hourColor as Number, minColor as Number, bgColor as Number) as Void {
        var key = Lang.format("$1$:$2$:$3$:$4$:$5$", [clock.hour, clock.min, hourColor, minColor, bgColor]);
        var tile = (_timeTile != null) ? (_timeTile as Graphics.BufferedBitmapReference).get() : null;
        if (tile == null || !key.equals(_timeKey)) {
            if (tile == null) {
                var ref = Graphics.createBufferedBitmap({:width => TIME_TILE_W, :height => TIME_TILE_H});
                _timeTile = ref;
                tile = ref.get();
            }
            if (tile == null) {
                drawStackedTime(dc, cx, cy, clock, hourColor, minColor);
                return;
            }
            var tdc = (tile as Graphics.BufferedBitmap).getDc();
            tdc.setColor(bgColor, bgColor);
            tdc.clear();
            drawStackedTime(tdc, TIME_TILE_W / 2, TIME_TILE_H / 2, clock, hourColor, minColor);
            _timeKey = key;
        }
        var t = new Graphics.AffineTransform();
        t.scale(TIME_SCALE, TIME_SCALE);
        dc.drawBitmap2(
            cx - (TIME_TILE_W * TIME_SCALE / 2.0f), cy + TIME_OFFSET_Y - (TIME_TILE_H * TIME_SCALE / 2.0f),
            tile as Graphics.BufferedBitmap,
            {:transform => t, :filterMode => Graphics.FILTER_MODE_BILINEAR}
        );
    }

    private function drawStackedTime(dc as Dc, cx as Number, cy as Number, clock as System.ClockTime, hourColor as Number, minColor as Number) as Void {
        var hourStr = clock.hour.format("%02d");
        var minStr = clock.min.format("%02d");

        // Hours are drawn last, overlapping the top of the minutes
        dc.setColor(minColor, Graphics.COLOR_TRANSPARENT);
        drawDigitPair(dc, cx, cy - 30, minStr);

        if (hourColor == minColor) {
            // Same color (night screen): a black outline keeps the overlapping digits readable
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            for (var dx = -2; dx <= 2; dx += 2) {
                for (var dy = -2; dy <= 2; dy += 2) {
                    drawDigitPair(dc, cx + dx, cy - 80 + dy, hourStr);
                }
            }
        }
        dc.setColor(hourColor, Graphics.COLOR_TRANSPARENT);
        drawDigitPair(dc, cx, cy - 80, hourStr);
    }

    private function drawDigitPair(dc as Dc, cx as Number, y as Number, text as String) as Void {
        var first = text.substring(0, 1) as String;
        // A leading 1 has empty space on its right, so the pair is set tighter
        var offset = first.equals("1") ? 20 : 22;
        dc.drawText(cx - offset, y, Graphics.FONT_NUMBER_THAI_HOT, first, Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(cx + offset, y, Graphics.FONT_NUMBER_THAI_HOT, text.substring(1, 2) as String, Graphics.TEXT_JUSTIFY_CENTER);
    }

    private function drawDateOnly(dc as Dc, cx as Number, y as Number, dateColor as Number) as Void {
        var now = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var dayIdx = (now.day_of_week - 1) % 7;
        var dateStr = Lang.format("$1$ $2$", [WatchUi.loadResource(DAY_IDS[dayIdx]) as String, now.day.format("%d")]);

        dc.setColor(dateColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, y, Graphics.FONT_SMALL, dateStr, Graphics.TEXT_JUSTIFY_CENTER);
    }

    // Alarm clock icon and alarm time (or number of alarms), above the time.
    // Connect IQ only exposes how many alarms are set, not their time: the time comes from the
    // app settings, and is shown only while at least one alarm is on.
    private function drawAlarms(dc as Dc, cx as Number, y as Number, color as Number) as Void {
        var count = System.getDeviceSettings().alarmCount;
        var text;
        if (count == 0) {
            text = WatchUi.loadResource(Rez.Strings.AlarmsNone) as String;
        } else if (_alarmTime.length() > 0) {
            text = _alarmTime;
        } else if (count == 1) {
            text = WatchUi.loadResource(Rez.Strings.AlarmsOne) as String;
        } else {
            text = Lang.format(WatchUi.loadResource(Rez.Strings.AlarmsMany) as String, [count]);
        }

        var font = Graphics.FONT_XTINY;
        var iconW = 16;
        var gap = 4;
        var left = cx - ((iconW + gap + dc.getTextWidthInPixels(text, font)) / 2);
        var ix = left + (iconW / 2);
        var iy = y + (dc.getFontHeight(font) / 2) + 1;

        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(left + iconW + gap, y, font, text, Graphics.TEXT_JUSTIFY_LEFT);

        dc.setPenWidth(2);
        dc.drawCircle(ix, iy, 6);
        // Bells
        dc.drawLine(ix - 7, iy - 5, ix - 4, iy - 8);
        dc.drawLine(ix + 7, iy - 5, ix + 4, iy - 8);
        // Hands
        dc.setPenWidth(1);
        dc.drawLine(ix, iy - 3, ix, iy);
        dc.drawLine(ix, iy, ix + 3, iy);
    }

    private function drawBottomSecondsAndDate(dc as Dc, cx as Number, height as Number, clock as System.ClockTime) as Void {
        if (_showSeconds && !_isSleeping) {
            dc.setColor(_fgColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, height - 48, Graphics.FONT_XTINY, clock.sec.format("%02d"), Graphics.TEXT_JUSTIFY_CENTER);
        }

        drawDateOnly(dc, cx, height - 30, _mutedColor);
    }

    private function getWeeklyRunKm() as Float {
        var totalMeters = 0.0f;
        var nowMoment = Time.now();
        var nowInfo = Gregorian.info(nowMoment, Time.FORMAT_SHORT);
        var daysSinceMonday = (nowInfo.day_of_week + 5) % 7;
        var secondsSinceMidnight = (nowInfo.hour * 3600) + (nowInfo.min * 60) + nowInfo.sec;
        var mondayEpoch = nowMoment.value() - (daysSinceMonday * 86400) - secondsSinceMidnight;

        var iter = UserProfile.getUserActivityHistory();
        if (iter == null) {
            return 0.0f;
        }
        var sample = iter.next();
        while (sample != null) {
            if (sample.startTime != null && sample.startTime.value() >= mondayEpoch) {
                if (sample.type == Activity.SPORT_RUNNING && sample.distance != null) {
                    totalMeters += (sample.distance as Float);
                }
            }
            sample = iter.next();
        }
        return totalMeters / 1000.0f;
    }
}
