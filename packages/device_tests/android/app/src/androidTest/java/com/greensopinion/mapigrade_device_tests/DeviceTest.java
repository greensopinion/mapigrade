package com.greensopinion.mapigrade_device_tests;

import android.opengl.EGL14;
import android.opengl.EGLConfig;
import android.opengl.EGLContext;
import android.opengl.EGLDisplay;
import android.opengl.EGLSurface;
import android.opengl.GLES20;
import android.util.Log;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.rule.ActivityTestRule;
import dev.flutter.plugins.integration_test.FlutterTestRunner;
import org.junit.Rule;
import org.junit.runner.RunWith;

@RunWith(FlutterTestRunner.class)
public class DeviceTest {
  // FlutterTestRunner ignores @BeforeClass.
  static {
    // Creates the directory in which the Dart tests save images.
    InstrumentationRegistry.getInstrumentation().getTargetContext().getExternalFilesDir(null);
    logGpu();
  }

  @Rule
  public ActivityTestRule<MainActivity> rule =
      new ActivityTestRule<>(MainActivity.class, true, false);

  private static void logGpu() {
    EGLDisplay display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY);
    int[] version = new int[2];
    EGL14.eglInitialize(display, version, 0, version, 1);
    int[] attributes = {
      EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
      EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
      EGL14.EGL_NONE
    };
    EGLConfig[] configs = new EGLConfig[1];
    int[] count = new int[1];
    EGL14.eglChooseConfig(display, attributes, 0, configs, 0, 1, count, 0);
    if (count[0] == 0) {
      Log.i("DeviceTest", "GPU unknown: no EGL config");
      return;
    }
    EGLContext context =
        EGL14.eglCreateContext(
            display,
            configs[0],
            EGL14.EGL_NO_CONTEXT,
            new int[] {EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE},
            0);
    EGLSurface surface =
        EGL14.eglCreatePbufferSurface(
            display,
            configs[0],
            new int[] {EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE},
            0);
    EGL14.eglMakeCurrent(display, surface, surface, context);
    Log.i(
        "DeviceTest",
        "GPU "
            + GLES20.glGetString(GLES20.GL_VENDOR)
            + " | "
            + GLES20.glGetString(GLES20.GL_RENDERER)
            + " | "
            + GLES20.glGetString(GLES20.GL_VERSION));
    EGL14.eglMakeCurrent(
        display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT);
    EGL14.eglDestroySurface(display, surface);
    EGL14.eglDestroyContext(display, context);
  }
}
