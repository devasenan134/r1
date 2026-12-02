package cc.craftingtable.r1.face

import com.facebook.react.uimanager.SimpleViewManager
import com.facebook.react.uimanager.ThemedReactContext
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView

/**
 * <R1FaceView/> in React Native = a FlutterView attached to the shared cat engine.
 * Touches on the face go straight to Flutter (taps, drags, the hunt); React Native
 * only learns about them through face → host events (e.g. "interrupt").
 *
 * A TextureView-backed FlutterView is used so React Native views (caption, gear)
 * can sit on top of the face without SurfaceView z-order surprises.
 */
class R1FaceViewManager : SimpleViewManager<FlutterView>() {
  override fun getName() = "R1FaceView"

  override fun createViewInstance(context: ThemedReactContext): FlutterView {
    val view = FlutterView(context, FlutterTextureView(context))
    view.attachToFlutterEngine(FaceEngine.engine(context))
    FaceEngine.resumed()
    return view
  }

  override fun onDropViewInstance(view: FlutterView) {
    view.detachFromFlutterEngine()
    super.onDropViewInstance(view)
  }
}
