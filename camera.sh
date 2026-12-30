#!/bin/bash
# Сборка APK в GitHub Codespaces. Запуск из папки репозитория: bash camera.sh
set -e
REPO="$(cd "$(dirname "$0")" && pwd)"
W="$HOME/apk"
rm -rf "$W/app" "$W/sdk/cmdline-tools"
mkdir -p "$W/jdk" "$W/app" "$W/sdk/cmdline-tools"
cd "$W"

echo "== 1/4 Java"
curl -fL -o jdk.tgz https://api.adoptium.net/v3/binary/latest/17/ga/linux/x64/jdk/hotspot/normal/eclipse
tar -xzf jdk.tgz -C jdk --strip-components=1
export JAVA_HOME="$W/jdk"

echo "== 2/4 Gradle"
curl -fL -o gradle.zip https://services.gradle.org/distributions/gradle-8.9-bin.zip
unzip -qo gradle.zip

echo "== 3/4 Android SDK"
CLT=$(curl -s https://developer.android.com/studio | grep -oE 'commandlinetools-linux-[0-9]+_latest.zip' | head -1)
curl -fL -o clt.zip "https://dl.google.com/android/repository/${CLT:-commandlinetools-linux-11076708_latest.zip}"
unzip -q clt.zip -d sdk/cmdline-tools
mv sdk/cmdline-tools/cmdline-tools sdk/cmdline-tools/latest
export ANDROID_HOME="$W/sdk"
SDKM="$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager"
yes | "$SDKM" --sdk_root="$ANDROID_HOME" --licenses > /dev/null
"$SDKM" --sdk_root="$ANDROID_HOME" "platforms;android-35" "build-tools;34.0.0" > /dev/null

mkdir -p 'app/.'
cat > 'app/build.gradle.kts' <<'__END__'
plugins {
    id("com.android.application") version "8.7.3"
    id("org.jetbrains.kotlin.android") version "2.0.21"
}
android {
    namespace = "my.camera"
    compileSdk = 35
    defaultConfig { applicationId = "my.camera"; minSdk = 29; targetSdk = 34; versionCode = 1; versionName = "1.0" }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
}
dependencies {
    implementation("androidx.camera:camera-camera2:1.4.1")
    implementation("androidx.camera:camera-lifecycle:1.4.1")
    implementation("androidx.camera:camera-view:1.4.1")
    implementation("androidx.activity:activity-ktx:1.9.3")
}
__END__
mkdir -p 'app/.'
cat > 'app/settings.gradle.kts' <<'__END__'
pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositories { google(); mavenCentral() } }
rootProject.name = "camera"
__END__
mkdir -p 'app/.'
cat > 'app/gradle.properties' <<'__END__'
android.useAndroidX=true
org.gradle.jvmargs=-Xmx2g
__END__
mkdir -p 'app/src/main'
cat > 'app/src/main/AndroidManifest.xml' <<'__END__'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-feature android:name="android.hardware.camera.any"/>
    <application android:label="Камера" android:icon="@drawable/ic"
        android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen">
        <activity android:name=".MainActivity" android:exported="true" android:screenOrientation="portrait">
            <intent-filter>
                <action android:name="android.intent.action.MAIN"/>
                <category android:name="android.intent.category.LAUNCHER"/>
            </intent-filter>
        </activity>
    </application>
</manifest>
__END__
mkdir -p 'app/src/main/java/my/camera'
cat > 'app/src/main/java/my/camera/MainActivity.kt' <<'__END__'
package my.camera

import android.Manifest
import android.content.ContentValues
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.provider.MediaStore
import android.view.Gravity
import android.view.ScaleGestureDetector
import android.view.View
import android.widget.*
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.*
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.view.CameraController
import androidx.camera.view.LifecycleCameraController
import androidx.camera.view.PreviewView

class MainActivity : ComponentActivity() {
    private lateinit var controller: LifecycleCameraController
    private lateinit var zooms: LinearLayout
    private val ask = registerForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) controller.bindToLifecycle(this) else { toast("Нужен доступ к камере"); finish() }
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        controller = LifecycleCameraController(this)
        controller.setEnabledUseCases(CameraController.IMAGE_CAPTURE)
        controller.imageCaptureMode = ImageCapture.CAPTURE_MODE_MAXIMIZE_QUALITY
        controller.imageCaptureResolutionSelector = ResolutionSelector.Builder()
            .setResolutionStrategy(ResolutionStrategy.HIGHEST_AVAILABLE_STRATEGY).build()

        val preview = PreviewView(this)
        preview.controller = controller
        // свой щипок: ниже 1x не опускаемся
        controller.isPinchToZoomEnabled = false
        val pinch = ScaleGestureDetector(this, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
            override fun onScale(d: ScaleGestureDetector): Boolean {
                val z = controller.zoomState.value ?: return true
                controller.setZoomRatio((z.zoomRatio * d.scaleFactor).coerceIn(1f, z.maxZoomRatio))
                return true
            }
        })
        preview.setOnTouchListener { _, e -> pinch.onTouchEvent(e); false }
        val root = FrameLayout(this)
        root.setBackgroundColor(Color.BLACK)
        // 3:4, чтобы снимок не обрезался под высоту экрана
        val w = resources.displayMetrics.widthPixels
        root.addView(preview, FrameLayout.LayoutParams(w, w * 4 / 3))

        zooms = LinearLayout(this).apply { gravity = Gravity.CENTER }
        lateinit var flash: TextView
        flash = button("Вспышка: выкл") {
            val (mode, name) = when (controller.imageCaptureFlashMode) {
                ImageCapture.FLASH_MODE_OFF -> ImageCapture.FLASH_MODE_AUTO to "авто"
                ImageCapture.FLASH_MODE_AUTO -> ImageCapture.FLASH_MODE_ON to "вкл"
                else -> ImageCapture.FLASH_MODE_OFF to "выкл"
            }
            controller.imageCaptureFlashMode = mode
            flash.text = "Вспышка: $name"
        }
        val shutter = View(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.WHITE)
                setStroke(dp(5), Color.GRAY)
            }
            setOnClickListener { shoot() }
        }
        val actions = LinearLayout(this).apply { gravity = Gravity.CENTER }
        actions.addView(flash, LinearLayout.LayoutParams(0, -2, 1f))
        actions.addView(shutter, LinearLayout.LayoutParams(dp(72), dp(72)))
        actions.addView(button("Сменить камеру") { flip() }, LinearLayout.LayoutParams(0, -2, 1f))

        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, 0, 0, dp(24))
            addView(zooms)
            addView(actions)
        }
        root.addView(panel, FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM))
        setContentView(root)
        controller.zoomState.observe(this) { showZoom(it) }
        ask.launch(Manifest.permission.CAMERA)
    }

    private fun showZoom(z: ZoomState) {
        val steps = listOf(1f, 2f, 3f, 5f, 10f).filter { it <= z.maxZoomRatio }
        val active = steps.lastOrNull { it <= z.zoomRatio + 0.01f }
        zooms.removeAllViews()
        for (s in steps) {
            val b = button("%.1fx".format(if (s == active) z.zoomRatio else s)) { controller.setZoomRatio(s) }
            if (s == active) b.setTextColor(Color.YELLOW)
            zooms.addView(b)
        }
    }

    private fun flip() {
        val next = if (controller.cameraSelector == CameraSelector.DEFAULT_BACK_CAMERA)
            CameraSelector.DEFAULT_FRONT_CAMERA else CameraSelector.DEFAULT_BACK_CAMERA
        if (controller.initializationFuture.isDone && controller.hasCamera(next)) controller.cameraSelector = next
    }

    private fun shoot() {
        if (!controller.initializationFuture.isDone) return
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, "IMG_${System.currentTimeMillis()}")
            put(MediaStore.MediaColumns.MIME_TYPE, "image/jpeg")
            put(MediaStore.MediaColumns.RELATIVE_PATH, "DCIM/MyCamera")
        }
        val out = ImageCapture.OutputFileOptions.Builder(
            contentResolver, MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values).build()
        controller.takePicture(out, mainExecutor, object : ImageCapture.OnImageSavedCallback {
            override fun onImageSaved(r: ImageCapture.OutputFileResults) = toast("Фото сохранено")
            override fun onError(e: ImageCaptureException) = toast("Ошибка: ${e.message}")
        })
    }

    private fun button(label: String, onClick: () -> Unit) = TextView(this).apply {
        text = label
        textSize = 15f
        gravity = Gravity.CENTER
        setTextColor(Color.WHITE)
        setPadding(dp(14), dp(14), dp(14), dp(14))
        setOnClickListener { onClick() }
    }

    private fun toast(s: String) { Toast.makeText(this, s, Toast.LENGTH_SHORT).show() }
    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
}
__END__
mkdir -p 'app/src/main/res/drawable'
cat > 'app/src/main/res/drawable/ic.xml' <<'__END__'
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
    <path android:fillColor="#000000" android:pathData="M0,0h108v108h-108z"/>
    <path android:fillColor="#FFD600" android:pathData="M54,24a30,30 0,1 0,0.1 0z"/>
    <path android:fillColor="#000000" android:pathData="M54,38a16,16 0,1 0,0.1 0z"/>
</vector>
__END__
echo "== 4/4 APK"
gradle-8.9/bin/gradle -p app assembleDebug
cp app/build/outputs/apk/debug/*.apk "$REPO/camera.apk"

cd "$REPO"
git add -f camera.apk
git commit -qm "Add APK [skip ci]" || true
git pull --rebase -q
git push -q
echo "ГОТОВО. Скачать: https://github.com/$GITHUB_REPOSITORY/raw/main/camera.apk"
