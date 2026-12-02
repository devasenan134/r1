package cc.craftingtable.r1

import cc.craftingtable.r1.face.R1FaceModule
import cc.craftingtable.r1.face.R1FaceViewManager
import cc.craftingtable.r1.net.R1NetModule
import cc.craftingtable.r1.settings.R1SettingsModule
import cc.craftingtable.r1.voice.R1VoiceModule
import com.facebook.react.ReactPackage
import com.facebook.react.bridge.NativeModule
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.uimanager.ViewManager

/** R1's native pieces: the Flutter face, private voice, settings and the LAN-only client. */
class R1Package : ReactPackage {
  @Deprecated("Migrate to BaseReactPackage when these become TurboModules")
  override fun createNativeModules(ctx: ReactApplicationContext): List<NativeModule> =
      listOf(R1FaceModule(ctx), R1VoiceModule(ctx), R1SettingsModule(ctx), R1NetModule(ctx))

  override fun createViewManagers(ctx: ReactApplicationContext): List<ViewManager<*, *>> =
      listOf(R1FaceViewManager())
}
