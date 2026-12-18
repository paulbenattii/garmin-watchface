import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class FR255WatchFaceApp extends Application.AppBase {
    private var _view as FR255WatchFaceView?;

    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() as [Views] or [Views, InputDelegates] {
        _view = new FR255WatchFaceView();
        return [_view as FR255WatchFaceView];
    }

    function onSettingsChanged() as Void {
        if (_view != null) {
            (_view as FR255WatchFaceView).loadSettings();
        }
        WatchUi.requestUpdate();
    }
}
