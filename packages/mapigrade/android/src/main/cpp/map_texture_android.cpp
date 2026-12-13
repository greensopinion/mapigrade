// Android render target. MapLibre renders through an EGL window surface on the
// Surface of an ImageReader that MapSurface owns. Its buffers are
// HardwareBuffers that Flutter samples through an image texture, so no pixels
// are copied and none pass through CPU memory. The session renders on a GPU
// device that wraps an EGL context that the map thread creates, with a context
// of its own in that context's share group, which it makes current on the
// surface for each frame.
//
// Each frame carries its frame id as its presentation time. MapSurface's
// listener thread passes each image to OnFrameImage, which publishes the frame
// into its display slot; the target keeps a global reference to the image of
// each slot. When Dart chooses a frame, FrameAvailable gives its image to
// Flutter, and SlotFreed closes the image when the slot becomes free. Both run
// under the BufferState lock.
//
// Threads: MapSurface is created, resized and released on Android's main
// thread, which is also Dart's UI thread. The reader's Surface goes to the map
// thread as an ANativeWindow in a target task, and the map thread creates the
// EGL objects. When the map thread has finished with a window, it posts a task
// to the main thread, which then closes the window's reader once the reader's
// images are closed. While the map sleeps, it has no session and no window
// surface, and no reader, except the reader of the image it keeps for Flutter
// to display while it is hidden in its shown application. The map thread never
// calls into Java.
#include <EGL/egl.h>
#include <android/log.h>
#include <android/looper.h>
#include <android/native_window.h>
#include <android/native_window_jni.h>
#include <dirent.h>
#include <dlfcn.h>
#include <jni.h>
#include <sys/eventfd.h>
#include <unistd.h>

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>
#include <utility>
#include <vector>

#include "image_slots.h"
#include "map_texture.h"
#include "map_texture_api.h"
#include "render_target.h"
#include "window_swap.h"

namespace map_texture {
namespace {

#define LOGE(...) \
  __android_log_print(ANDROID_LOG_ERROR, "mapigrade", __VA_ARGS__)
#define LOGW(...) \
  __android_log_print(ANDROID_LOG_WARN, "mapigrade", __VA_ARGS__)

// Set by JNI_OnLoad and nativeInit; the references are global.
JavaVM* java_vm = nullptr;
jclass map_surface_class = nullptr;
jmethodID map_surface_init = nullptr;
jmethodID map_surface_id = nullptr;
jmethodID map_surface_resize = nullptr;
jmethodID map_surface_release_window = nullptr;
jmethodID map_surface_release = nullptr;
jmethodID map_surface_push = nullptr;
jmethodID map_surface_close_image = nullptr;
jmethodID map_surface_release_readers = nullptr;

struct MethodLookup {
  jmethodID* id;
  const char* name;
  const char* signature;
};

// The methods of MapSurface that this file calls. nativeInit looks up each
// one, and scripts/check_jni_methods.py reads the class and the entries
// between the two markers to check a shrunk APK. Keep each entry on one line.
// clang-format off
// JNI-LOOKUPS-BEGIN
constexpr char kMapSurfaceClass[] = "com/greensopinion/mapigrade/MapSurface";
constexpr MethodLookup kMapSurfaceMethods[] = {
    {&map_surface_init, "<init>", "(Lio/flutter/view/TextureRegistry;J)V"},
    {&map_surface_id, "id", "()J"},
    {&map_surface_resize, "resize", "(IIJ)Landroid/view/Surface;"},
    {&map_surface_release_window, "releaseWindow", "(J)V"},
    {&map_surface_release, "release", "()V"},
    {&map_surface_push, "push", "(Landroid/media/Image;)V"},
    {&map_surface_close_image, "closeImage", "(Landroid/media/Image;)V"},
    {&map_surface_release_readers, "releaseReaders", "(Landroid/media/Image;)V"},
};
// JNI-LOOKUPS-END
// clang-format on

std::mutex cache_dir_mutex;
std::string cache_dir;
// Dart can load this library without the plugin, which skips it where maps
// can't be created; map_texture_android_initialized reports this flag.
std::atomic<bool> initialized{false};

// The TextureRegistry of each engine that attached the plugin, as a global
// reference, by token. nativeInit adds an engine's registry and nativeDetach
// removes it.
std::mutex registries_mutex;
int64_t next_token = 1;
std::unordered_map<int64_t, jobject>& Registries() {
  static auto* registries = new std::unordered_map<int64_t, jobject>();
  return *registries;
}

// A local reference to the registry of the engine `engine`, or null.
jobject NewRegistryRef(JNIEnv* env, int64_t engine) {
  std::lock_guard lock(registries_mutex);
  auto it = Registries().find(engine);
  return it == Registries().end() ? nullptr : env->NewLocalRef(it->second);
}

// The JNIEnv of the calling thread, which must be attached to the VM (the main
// thread is).
JNIEnv* Env() {
  JNIEnv* env = nullptr;
  if (java_vm == nullptr ||
      java_vm->GetEnv(reinterpret_cast<void**>(&env), JNI_VERSION_1_6) !=
          JNI_OK) {
    return nullptr;
  }
  return env;
}

bool OnMainThread() { return gettid() == getpid(); }

// Clears and logs a pending Java exception; returns whether there was one.
bool CheckException(JNIEnv* env, const char* what) {
  if (!env->ExceptionCheck()) return false;
  env->ExceptionDescribe();
  env->ExceptionClear();
  LOGE("%s threw an exception", what);
  return true;
}

using WindowRef = std::shared_ptr<ANativeWindow>;
using WindowSurfaces = map_texture::WindowSwap<EGLSurface, WindowRef>;

// For tests (design D431 of the keep-android-readers-open change).
std::atomic<bool> check_windows{false};
std::atomic<int32_t> closed_windows{0};
std::atomic<int64_t> window_delay_ms{0};
std::atomic<int32_t> open_readers{0};
std::atomic<int32_t> installed_windows{0};
std::atomic<int32_t> target_replacements{0};

// Map thread. Counts `window` if its reader is closed.
void CheckWindow(const WindowRef& window) {
  if (!check_windows || window == nullptr) return;
  if (ANativeWindow_getWidth(window.get()) < 0) ++closed_windows;
}

using PresentationTimeFn = EGLBoolean (*)(EGLDisplay, EGLSurface, int64_t);

std::string EglError(const char* what) {
  char message[96];
  std::snprintf(message, sizeof(message), "%s failed with EGL error 0x%x", what,
                eglGetError());
  return message;
}

class AndroidSurfaceTarget : public SurfaceRenderTarget {
 public:
  AndroidSurfaceTarget(std::weak_ptr<MapTexture> owner)
      : owner_(std::move(owner)) {}

  ~AndroidSurfaceTarget() override {
    // Unregister() released MapSurface; this covers a failed create.
    if (map_surface_ != nullptr) {
      if (JNIEnv* env = Env()) env->DeleteGlobalRef(map_surface_);
    }
  }

  // Main thread. Creates the image texture in `registry` through MapSurface.
  bool Init(JNIEnv* env, jobject registry) {
    jobject local = env->NewObject(map_surface_class, map_surface_init,
                                   registry, reinterpret_cast<jlong>(this));
    if (CheckException(env, "creating the image texture") ||
        local == nullptr) {
      return false;
    }
    map_surface_ = env->NewGlobalRef(local);
    env->DeleteLocalRef(local);
    texture_id_ = env->CallLongMethod(map_surface_, map_surface_id);
    return !CheckException(env, "MapSurface.id");
  }

  // Six display slots share the one image texture.
  int slot_count() const override { return kChoiceReleasedBufferCount; }
  int64_t texture_id(int) const override { return texture_id_; }

  // Main thread. A new physical size makes MapSurface create a reader of that
  // size, whose Surface replaces the window on the map thread before the map
  // thread applies the resize.
  void WillResize(const TargetSize& size) override {
    if (size.physical_width == requested_width_ &&
        size.physical_height == requested_height_) {
      return;
    }
    requested_width_ = size.physical_width;
    requested_height_ = size.physical_height;
    if (!released_) CreateReader();
  }

  // Main thread. The sleep, queued before this target task, has detached the
  // session. Returns when the map thread has destroyed the window surface and
  // the slots' images are closed; the readers are closed once the main thread
  // has run the tasks that release their windows. A sleep that keeps the
  // displayed frame keeps the image Flutter displays, which the map thread
  // took out of its slot, and its reader, whose free buffers it discards
  // (design D299 of the light-sleep-when-covered change).
  void WillSleep(SleepKind kind, int) override {
    JNIEnv* env = Env();
    if (released_) {
      if (kind == SleepKind::kKeepNothing && env != nullptr) {
        CloseKeptImage(env);
      }
      return;
    }
    released_ = true;
    auto owner = owner_.lock();
    if (!owner) return;
    owner->RunTargetTask(
        [this](mln_render_session, const TargetSize&) {
          DestroyWindowSurface();
        },
        /*wait=*/true);
    owner->ResetSlots();
    if (env == nullptr || map_surface_ == nullptr) return;
    CloseImages(env, images_.TakeDeferred());
    if (kind == SleepKind::kKeepNothing) CloseKeptImage(env);
    env->CallVoidMethod(map_surface_, map_surface_release_readers,
                        images_.Kept());
    CheckException(env, "MapSurface.releaseReaders");
  }

  // Main thread: creates a reader of the latest size, whose window the map
  // thread receives before the wake.
  void WillWake() override {
    if (!released_) return;
    released_ = false;
    CreateReader();
  }

  // MapSurface's listener thread: the image of frame `frame_id` arrived.
  // Returns whether a slot keeps it; otherwise the caller closes it.
  bool OnFrameImage(JNIEnv* env, uint64_t frame_id, jobject image) {
    auto owner = owner_.lock();
    if (!owner) return false;
    return owner->OnFrameImage(frame_id, [&](int slot) {
      CloseImages(env, images_.Publish(slot, env->NewGlobalRef(image)));
    });
  }

  // Main thread, under the BufferState lock. The first frame after a wake
  // replaces the image kept during the sleep.
  void FrameAvailable(int slot) override {
    JNIEnv* env = Env();
    if (env == nullptr || map_surface_ == nullptr) return;
    auto display = images_.Displayed(slot);
    CloseImages(env, display.deferred);
    if (display.image == nullptr) return;
    env->CallVoidMethod(map_surface_, map_surface_push, display.image);
    CheckException(env, "MapSurface.push");
    if (display.kept != nullptr) CloseImage(env, display.kept);
  }

  // Map thread, under the BufferState lock.
  void KeepImageLocked(int slot) override { images_.KeepLocked(slot); }

  // Under the BufferState lock, on the main thread, the listener thread or the
  // map thread. The map thread frees a slot with an image when render_update
  // queued a frame on the surface but reported none; it doesn't call into Java,
  // so the image is closed by the next call on another thread.
  void SlotFreed(int slot) override {
    JNIEnv* env = Env();
    jobject image = images_.Freed(slot, env != nullptr);
    if (image != nullptr) CloseImage(env, image);
  }

  // Map thread.

  // Sets the frame id as the presentation time of the next frame that the
  // session queues on the window, so that the image tells which frame it
  // holds.
  void WillRender(uint64_t frame_id) override {
    CheckWindow(window_.window());
    if (window_.surface() == EGL_NO_SURFACE || presentation_time_ == nullptr) {
      return;
    }
    if (!presentation_time_(display_, window_.surface(),
                            static_cast<int64_t>(frame_id))) {
      Report(EglError("eglPresentationTimeANDROID"));
    }
  }

  mln_status Attach(mln_map map, const TargetSize& size,
                    const mln_render_session_attach_options& options,
                    mln_render_session* out_session,
                    const AsyncCall& call) override {
    if (!EnsureDisplay()) return MLN_STATUS_NATIVE_ERROR;
    EGLSurface surface = window_.surface();
    if (surface == EGL_NO_SURFACE) return MLN_STATUS_NATIVE_ERROR;
    if (gpu_device_ == MLN_HANDLE_NULL) {
      mln_gpu_device_descriptor device{};
      device.size = sizeof(device);
      device.kind = MLN_GPU_DEVICE_KIND_EGL;
      device.data.egl.display = display_;
      device.data.egl.config = config_;
      device.data.egl.share_context = context_;
      mln_status status =
          mln_gpu_device_wrap(&device, &gpu_device_, call.diagnostic);
      if (status != MLN_STATUS_OK) return status;
    }
    mln_render_target target = Target(size, surface);
    window_.Attached();
    return mln_map_attach(map, &target, gpu_device_, &options, out_session,
                          call.completion, call.diagnostic);
  }

  mln_status SetTarget(mln_render_session session, const TargetSize& size,
                       const AsyncCall& call) override {
    EGLSurface surface = window_.surface();
    if (surface == EGL_NO_SURFACE) return MLN_STATUS_NATIVE_ERROR;
    // A replacement with the surface that the session presents through makes
    // a new EGL context and renderer, and a replacement per Flutter frame
    // crashed an Adreno driver (design D517 of the
    // fix-adreno-terrain-resize-crash change).
    if (window_.session_has_surface()) {
      return mln_render_session_resize(session, size.extent, call.completion,
                                       call.diagnostic);
    }
    ++target_replacements;
    mln_render_target target = Target(size, surface);
    return mln_render_session_set_target(session, &target, call.completion,
                                         call.diagnostic);
  }

  bool CanPresent() const override { return window_.surface() != EGL_NO_SURFACE; }

  void ReleaseSurfaces() override {
    if (gpu_device_ != MLN_HANDLE_NULL) mln_gpu_device_release(gpu_device_);
    gpu_device_ = MLN_HANDLE_NULL;
    if (display_ == EGL_NO_DISPLAY) return;
    // The session's context was released with the session.
    eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    DestroyWindowSurface();
    if (context_ != EGL_NO_CONTEXT) {
      eglDestroyContext(display_, context_);
      context_ = EGL_NO_CONTEXT;
    }
    // The display is the process's default display, which Flutter may use
    // too, so it is not terminated.
    eglReleaseThread();
  }

  // The thread that disposes the map (the main thread), after the map thread
  // has stopped.
  void Unregister() override {
    JNIEnv* env = Env();
    if (env == nullptr || map_surface_ == nullptr) return;
    // Stops the listener thread and closes every image.
    env->CallVoidMethod(map_surface_, map_surface_release);
    CheckException(env, "MapSurface.release");
    for (jobject image : images_.TakeAll()) env->DeleteGlobalRef(image);
    env->DeleteGlobalRef(map_surface_);
    map_surface_ = nullptr;
  }

 private:
  // Main thread. Creates a reader of the requested size and sends its
  // surface to the map thread. Before the first resize there is no size.
  // The generation makes the previous window stale (design D358 of the
  // skip-closed-android-windows change).
  void CreateReader() {
    if (requested_width_ == 0 || requested_height_ == 0) return;
    JNIEnv* env = Env();
    if (env == nullptr || map_surface_ == nullptr) return;
    uint64_t generation = ++window_generation_;
    jobject surface = env->CallObjectMethod(
        map_surface_, map_surface_resize, static_cast<jint>(requested_width_),
        static_cast<jint>(requested_height_), static_cast<jlong>(generation));
    if (CheckException(env, "MapSurface.resize") || surface == nullptr) {
      return;
    }
    ANativeWindow* window = ANativeWindow_fromSurface(env, surface);
    env->DeleteLocalRef(surface);
    if (window == nullptr) {
      LOGE("ANativeWindow_fromSurface returned null");
      ReleaseWindow(generation);
      return;
    }
    SendWindow(NewWindowRef(window, generation), generation);
  }

  // Main thread. The last reference can be released on the main thread or the
  // map thread, when no task and no window surface uses the window any more.
  // MapSurface may then close the window's reader (design D430 of the
  // keep-android-readers-open change).
  WindowRef NewWindowRef(ANativeWindow* window, uint64_t generation) {
    return WindowRef(
        window, [this, owner = owner_, generation](ANativeWindow* released) {
          ANativeWindow_release(released);
          PostToPlatformThread([this, owner, generation] {
            // The map owns this target, and both are destroyed on this thread.
            if (auto map = owner.lock()) ReleaseWindow(generation);
          });
        });
  }

  // Main thread.
  void ReleaseWindow(uint64_t generation) {
    JNIEnv* env = Env();
    if (env == nullptr || map_surface_ == nullptr) return;
    env->CallVoidMethod(map_surface_, map_surface_release_window,
                        static_cast<jlong>(generation));
    CheckException(env, "MapSurface.releaseWindow");
  }

  // Main thread. Queues the replacement of the window for the map thread. If
  // the map thread stops first, the task is dropped and releases the window.
  void SendWindow(WindowRef window, uint64_t generation) {
    if (auto owner = owner_.lock()) {
      owner->RunTargetTask(
          [this, window, generation](mln_render_session session,
                                     const TargetSize&) {
            ReplaceWindow(window, generation, session);
          },
          /*wait=*/false);
    }
  }

  // Map thread. Creates the window surface on `window` and makes the session
  // present through it. Afterwards the window surface that no session uses
  // is destroyed and its window released: the previous one, or the new one
  // if the session refused the replacement (design D331 of the
  // report-failed-target-replacement change). A window of an older
  // `generation` is skipped: the window task of a later reader follows (design
  // D358 of the skip-closed-android-windows change).
  void ReplaceWindow(WindowRef window, uint64_t generation,
                     mln_render_session session) {
    CheckWindow(window_.window());
    if (generation != window_generation_) return;
    if (!EnsureDisplay()) return;
    EGLSurface surface =
        eglCreateWindowSurface(display_, config_, window.get(), nullptr);
    if (surface == EGL_NO_SURFACE) {
      std::string error = EglError("eglCreateWindowSurface");
      // A later reader may have replaced this one after the check above.
      if (generation == window_generation_) {
        Report(error);
      } else {
        LOGW("%s for a replaced window", error.c_str());
      }
      return;
    }
    SetNonBlockingSwap(surface);
    if (int64_t delay_ms = window_delay_ms; delay_ms > 0) {
      std::this_thread::sleep_for(std::chrono::milliseconds(delay_ms));
    }
    CheckWindow(window);
    window_.Begin(surface, std::move(window));
    auto owner = owner_.lock();
    if (session == MLN_HANDLE_NULL || !owner) {
      DestroyRetired(window_.Finish());
      return;
    }
    ++installed_windows;
    // ReplaceSessionTarget() reports the failure to Dart.
    TargetReplacement replacement = owner->ReplaceSessionTarget();
    if (replacement == TargetReplacement::kRefused) {
      LOGE("the session refused the window replacement and keeps its window");
    } else if (replacement == TargetReplacement::kSessionEnded) {
      LOGE("the window replacement failed and ended the session");
    }
    DestroyRetired(window_.Finish(replacement));
  }

  // Closes the image kept during a sleep, and with it its reader, once that is
  // no longer current.
  void CloseKeptImage(JNIEnv* env) {
    jobject image = images_.TakeKept();
    if (image == nullptr || map_surface_ == nullptr) return;
    CloseImage(env, image);
  }

  void CloseImages(JNIEnv* env, const std::vector<jobject>& images) {
    for (jobject image : images) CloseImage(env, image);
  }

  void CloseImage(JNIEnv* env, jobject image) {
    env->CallVoidMethod(map_surface_, map_surface_close_image, image);
    CheckException(env, "MapSurface.closeImage");
    env->DeleteGlobalRef(image);
  }

  // Map thread, for a new window surface. With swap interval 0 the window
  // queues frames in async mode: a frame replaces a queued frame that the
  // listener hasn't acquired yet, and eglSwapBuffers never waits for a buffer
  // to be released. A swap that waited could deadlock with the main thread's
  // waits for the map thread (dispose, sleep). The interval is a
  // property of the surface, and is set through the share context, which the
  // session doesn't use.
  void SetNonBlockingSwap(EGLSurface surface) {
    if (!eglMakeCurrent(display_, surface, surface, context_)) {
      Report(EglError("eglMakeCurrent"));
      return;
    }
    if (!eglSwapInterval(display_, 0)) Report(EglError("eglSwapInterval"));
    eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
  }

  void DestroyWindowSurface() { DestroyRetired(window_.Clear()); }

  // Destroys the surface before `retired` releases its window.
  void DestroyRetired(const WindowSurfaces::Retired& retired) {
    if (retired.surface != EGL_NO_SURFACE) {
      eglDestroySurface(display_, retired.surface);
    }
  }

  bool EnsureDisplay() {
    if (display_ != EGL_NO_DISPLAY) return true;
    EGLDisplay display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (display == EGL_NO_DISPLAY || !eglInitialize(display, nullptr, nullptr)) {
      Report(EglError("eglInitialize"));
      return false;
    }
    const EGLint attributes[] = {
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
        EGL_SURFACE_TYPE,    EGL_WINDOW_BIT,
        EGL_RED_SIZE,        8,
        EGL_GREEN_SIZE,      8,
        EGL_BLUE_SIZE,       8,
        EGL_ALPHA_SIZE,      8,
        EGL_DEPTH_SIZE,      24,
        EGL_STENCIL_SIZE,    8,
        EGL_NONE,
    };
    EGLint count = 0;
    if (!eglChooseConfig(display, attributes, &config_, 1, &count) ||
        count < 1) {
      Report("no EGL config supports OpenGL ES 3 window surfaces");
      return false;
    }
    // The context that the session's context shares objects with.
    const EGLint context_attributes[] = {EGL_CONTEXT_CLIENT_VERSION, 3,
                                         EGL_NONE};
    eglBindAPI(EGL_OPENGL_ES_API);
    context_ = eglCreateContext(display, config_, EGL_NO_CONTEXT,
                                context_attributes);
    if (context_ == EGL_NO_CONTEXT) {
      Report(EglError("eglCreateContext"));
      return false;
    }
    display_ = display;
    presentation_time_ = reinterpret_cast<PresentationTimeFn>(
        eglGetProcAddress("eglPresentationTimeANDROID"));
    if (presentation_time_ == nullptr) {
      Report("eglPresentationTimeANDROID isn't available");
    }
    return true;
  }

  mln_render_target Target(const TargetSize& size, EGLSurface surface) {
    mln_render_target target{};
    target.size = sizeof(target);
    target.kind = MLN_RENDER_TARGET_KIND_OPEN_GL_SURFACE;
    target.data.open_gl_surface.logical_size = size.logical_size();
    target.data.open_gl_surface.surface = surface;
    return target;
  }

  void Report(const std::string& message) {
    LOGE("%s", message.c_str());
    if (auto owner = owner_.lock()) owner->ReportRenderError(message);
  }

  const std::weak_ptr<MapTexture> owner_;

  // Main thread.
  jobject map_surface_ = nullptr;
  ImageSlots<jobject> images_;
  int64_t texture_id_ = 0;
  uint32_t requested_width_ = 0;
  uint32_t requested_height_ = 0;
  // Whether WillSleep() released the reader.
  bool released_ = false;

  // Incremented on the main thread for each reader, read on the map thread.
  std::atomic<uint64_t> window_generation_{0};

  // Map thread.
  EGLDisplay display_ = EGL_NO_DISPLAY;
  EGLConfig config_ = nullptr;
  WindowSurfaces window_;
  // The share group's root, which the GPU device wraps; current only while
  // the map thread sets a window surface's swap interval.
  EGLContext context_ = EGL_NO_CONTEXT;
  // Made at the first attachment.
  mln_gpu_device gpu_device_ = MLN_HANDLE_NULL;
  PresentationTimeFn presentation_time_ = nullptr;
};

}  // namespace

std::unique_ptr<RenderTarget> CreatePlatformRenderTarget(
    std::weak_ptr<MapTexture> owner, bool copy_free, int64_t engine,
    std::string* out_error) {
  // MapSurface belongs to the main thread, which runs Dart's UI
  // isolate unless the merged platform and UI thread is turned off.
  if (!OnMainThread()) {
    LOGE("map_texture_create must be called on the main thread; is the merged "
         "platform and UI thread turned off?");
    return nullptr;
  }
  JNIEnv* env = Env();
  if (env == nullptr || map_surface_class == nullptr) {
    LOGE("map_texture_create called before the plugin was attached");
    return nullptr;
  }
  jobject registry = NewRegistryRef(env, engine);
  if (registry == nullptr) {
    *out_error = kEngineDetachedError;
    return nullptr;
  }
  auto target = std::make_unique<AndroidSurfaceTarget>(std::move(owner));
  bool initialized = target->Init(env, registry);
  env->DeleteLocalRef(registry);
  if (!initialized) return nullptr;
  return target;
}

std::string PlatformCachePath() {
  std::lock_guard lock(cache_dir_mutex);
  if (cache_dir.empty()) return {};
  return cache_dir + "/mapigrade.db";
}

// The FFI reads /android_asset/ from the APK's assets/ directory.
std::string PlatformAssetPath() { return "/android_asset/flutter_assets"; }

void RunInPlatformScope(const std::function<void()>& work) { work(); }

namespace {

// Tasks for the main thread. The main thread's looper runs them when
// platform_tasks_fd, an eventfd, becomes readable.
std::mutex platform_tasks_mutex;
std::vector<std::function<void()>> platform_tasks;
int platform_tasks_fd = -1;

int RunPlatformTasks(int fd, int, void*) {
  uint64_t count = 0;
  read(fd, &count, sizeof(count));
  std::vector<std::function<void()>> tasks;
  {
    std::lock_guard lock(platform_tasks_mutex);
    tasks.swap(platform_tasks);
  }
  for (auto& task : tasks) task();
  return 1;
}

// Main thread. Registers platform_tasks_fd with the main thread's looper,
// once.
void InitPlatformTasks() {
  std::lock_guard lock(platform_tasks_mutex);
  if (platform_tasks_fd >= 0) return;
  ALooper* looper = ALooper_forThread();
  if (looper == nullptr) {
    LOGE("the main thread has no looper; disposed maps won't be released");
    return;
  }
  int fd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
  if (fd < 0) {
    LOGE("eventfd failed; disposed maps won't be released");
    return;
  }
  ALooper_acquire(looper);
  if (ALooper_addFd(looper, fd, ALOOPER_POLL_CALLBACK, ALOOPER_EVENT_INPUT,
                    RunPlatformTasks, nullptr) != 1) {
    LOGE("ALooper_addFd failed; disposed maps won't be released");
    ALooper_release(looper);
    close(fd);
    return;
  }
  platform_tasks_fd = fd;
}

}  // namespace

void PostToPlatformThread(std::function<void()> task) {
  int fd = -1;
  {
    std::lock_guard lock(platform_tasks_mutex);
    if (platform_tasks_fd < 0) return;
    platform_tasks.push_back(std::move(task));
    fd = platform_tasks_fd;
  }
  uint64_t one = 1;
  write(fd, &one, sizeof(one));
}

}  // namespace map_texture

using map_texture::AndroidSurfaceTarget;

extern "C" {

JNIEXPORT jint JNI_OnLoad(JavaVM* vm, void*) {
  map_texture::java_vm = vm;
  return JNI_VERSION_1_6;
}

// Returns the token of the engine's registry, or 0 if the plugin can't create
// maps.
JNIEXPORT jlong JNICALL
Java_com_greensopinion_mapigrade_MapigradePlugin_nativeInit(
    JNIEnv* env, jobject, jobject registry, jobject context,
    jstring cache_dir) {
  using namespace map_texture;
  if (map_surface_class == nullptr) {
    jclass surface_class = env->FindClass(kMapSurfaceClass);
    if (CheckException(env, "FindClass(MapSurface)") || surface_class == nullptr) {
      return 0;
    }
    // A method is missing when the application's code shrinker removed or
    // renamed it. Calling a null method id aborts the process, so the plugin
    // creates no maps instead.
    bool found_all = true;
    for (const MethodLookup& lookup : kMapSurfaceMethods) {
      *lookup.id =
          env->GetMethodID(surface_class, lookup.name, lookup.signature);
      // A failed lookup leaves a NoSuchMethodError pending.
      if (CheckException(env, "GetMethodID") || *lookup.id == nullptr) {
        LOGE("%s has no method %s%s; the plugin can't create maps",
             kMapSurfaceClass, lookup.name, lookup.signature);
        found_all = false;
      }
    }
    if (!found_all) {
      env->DeleteLocalRef(surface_class);
      return 0;
    }
    map_surface_class = static_cast<jclass>(env->NewGlobalRef(surface_class));
    env->DeleteLocalRef(surface_class);
  }
  {
    const char* path = env->GetStringUTFChars(cache_dir, nullptr);
    std::lock_guard lock(cache_dir_mutex);
    map_texture::cache_dir = path;
    env->ReleaseStringUTFChars(cache_dir, path);
  }
  // Once per process; later calls return MLN_STATUS_OK at once. The
  // application context outlives every activity.
  mln_diagnostic diagnostic{};
  diagnostic.size = sizeof(diagnostic);
  mln_status status = mln_android_init(env, context, &diagnostic);
  if (status != MLN_STATUS_OK) {
    LOGE("mln_android_init failed with status %d: %s", static_cast<int>(status),
         diagnostic.message);
  }
  InitPlatformTasks();
  std::lock_guard lock(registries_mutex);
  int64_t token = next_token++;
  Registries()[token] = env->NewGlobalRef(registry);
  initialized = true;
  return static_cast<jlong>(token);
}

MAP_TEXTURE_EXPORT int32_t map_texture_android_initialized() {
  return map_texture::initialized ? 1 : 0;
}

// The engine of `token` detached the plugin: removes its registry and releases
// the maps that Dart in that engine created and didn't dispose.
JNIEXPORT void JNICALL
Java_com_greensopinion_mapigrade_MapigradePlugin_nativeDetach(
    JNIEnv* env, jobject, jlong token) {
  using namespace map_texture;
  {
    std::lock_guard lock(registries_mutex);
    auto it = Registries().find(token);
    if (it != Registries().end()) {
      env->DeleteGlobalRef(it->second);
      Registries().erase(it);
    }
  }
  DisposeEngineMaps(token);
}

// The activity of the engine of `token` stopped (`asleep`) or started.
JNIEXPORT void JNICALL
Java_com_greensopinion_mapigrade_MapigradePlugin_nativeSetAsleep(
    JNIEnv*, jobject, jlong token, jboolean asleep) {
  map_texture::SetEngineAsleep(token, asleep);
}

JNIEXPORT void JNICALL
Java_com_greensopinion_mapigrade_MapigradePlugin_nativeReduceMemoryUse(
    JNIEnv*, jobject) {
  map_texture::ReduceAllMemoryUse();
}

JNIEXPORT jboolean JNICALL
Java_com_greensopinion_mapigrade_MapSurface_nativeFrameImage(
    JNIEnv* env, jobject, jlong target, jlong frame_id, jobject image) {
  return reinterpret_cast<AndroidSurfaceTarget*>(target)->OnFrameImage(
             env, static_cast<uint64_t>(frame_id), image)
             ? JNI_TRUE
             : JNI_FALSE;
}

JNIEXPORT void JNICALL
Java_com_greensopinion_mapigrade_MapSurface_nativeReadersChanged(
    JNIEnv*, jobject, jint change) {
  map_texture::open_readers += change;
}

int32_t map_texture_closed_windows_for_testing(int32_t reset) {
  if (reset == 0) return map_texture::closed_windows;
  map_texture::check_windows = true;
  return map_texture::closed_windows.exchange(0);
}

void map_texture_set_window_delay_for_testing(int64_t delay_ms) {
  map_texture::window_delay_ms = delay_ms;
}

int32_t map_texture_open_readers_for_testing(void) {
  return map_texture::open_readers;
}

int32_t map_texture_installed_windows_for_testing(int32_t reset) {
  return reset == 0 ? map_texture::installed_windows.load()
                    : map_texture::installed_windows.exchange(0);
}

int32_t map_texture_target_replacements_for_testing(int32_t reset) {
  return reset == 0 ? map_texture::target_replacements.load()
                    : map_texture::target_replacements.exchange(0);
}

// Measurement functions.

int32_t map_texture_process_thread_count(void) {
  DIR* tasks = opendir("/proc/self/task");
  if (tasks == nullptr) return -1;
  int32_t count = 0;
  while (dirent* entry = readdir(tasks)) {
    if (entry->d_name[0] != '.') ++count;
  }
  closedir(tasks);
  return count;
}

// The process's proportional set size (PSS).
int64_t map_texture_memory_footprint(void) {
  FILE* file = std::fopen("/proc/self/smaps_rollup", "r");
  if (file == nullptr) return -1;
  char line[256];
  int64_t pss_kb = -1;
  while (std::fgets(line, sizeof(line), file) != nullptr) {
    long long value = 0;
    if (std::sscanf(line, "Pss: %lld kB", &value) == 1) {
      pss_kb = value;
      break;
    }
  }
  std::fclose(file);
  return pss_kb < 0 ? -1 : pss_kb * 1024;
}

// AThermal_getCurrentThermalStatus (API level 30) mapped to the scale of
// NSProcessInfoThermalState: none 0; light and moderate 1; severe 2; critical,
// emergency and shutdown 3. -1 on API level 29.
int32_t map_texture_thermal_state(void) {
  using Acquire = void* (*)();
  using Status = int (*)(void*);
  static void* manager = [] () -> void* {
    void* library = dlopen("libandroid.so", RTLD_NOW);
    if (library == nullptr) return nullptr;
    auto acquire =
        reinterpret_cast<Acquire>(dlsym(library, "AThermal_acquireManager"));
    return acquire != nullptr ? acquire() : nullptr;
  }();
  static auto status = reinterpret_cast<Status>(
      dlsym(RTLD_DEFAULT, "AThermal_getCurrentThermalStatus"));
  if (manager == nullptr || status == nullptr) return -1;
  int value = status(manager);
  if (value < 0) return -1;
  if (value == 0) return 0;
  if (value <= 2) return 1;
  if (value == 3) return 2;
  return 3;
}

}  // extern "C"
