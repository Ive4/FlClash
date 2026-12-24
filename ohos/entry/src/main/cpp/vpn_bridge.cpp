#include <atomic>
#include <cerrno>
#include <cstdint>
#include <cstring>
#include <dlfcn.h>
#include <fcntl.h>
#include <mutex>
#include <poll.h>
#include <string>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#include <hilog/log.h>
#include <napi/native_api.h>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200
#define LOG_TAG "FlClashVpn"

namespace {

struct ConcordOhosHost {
  void* context;
  bool (*protect)(void* context, int32_t fd);
  void (*release)(void* context);
};

using ConcordStartFn = int32_t (*)();
using ConcordSetHostFn = int32_t (*)(const ConcordOhosHost*);
using ConcordListenFn = int32_t (*)(const char*, const char*);
using ConcordListenStopFn = void (*)();
using ConcordAdoptFdFn = uint64_t (*)(int32_t);
using DeliverFn = bool (*)(void*, const uint8_t*, size_t);
using ReleaseFn = void (*)(void*);
using ConcordOpenCbFn = uint64_t (*)(DeliverFn, void*, ReleaseFn);
using ConcordSendFn = int32_t (*)(uint64_t, const uint8_t*, size_t);
using ConcordCloseFn = void (*)(uint64_t);

struct ConcordSymbols {
  void* handle = nullptr;
  ConcordStartFn start = nullptr;
  ConcordSetHostFn setHost = nullptr;
  ConcordListenFn listen = nullptr;
  ConcordListenStopFn listenStop = nullptr;
  ConcordAdoptFdFn adoptFd = nullptr;
  ConcordOpenCbFn openCallback = nullptr;
  ConcordSendFn send = nullptr;
  ConcordCloseFn close = nullptr;
};

std::mutex g_mutex;
ConcordSymbols g_sym;
bool g_coreStarted = false;
bool g_listening = false;
bool g_listenStopped = false;
std::string g_socketPath;
std::string g_token;
std::string g_ctlPath;
uint64_t g_internalSession = 0;
std::atomic<uint64_t> g_internalReqId{1};

std::mutex g_fdMutex;
std::atomic<bool> g_fdCancelled{false};
int g_fdListenSock = -1;
std::string g_fdSockPath;

bool noopDeliver(void*, const uint8_t*, size_t) {
  return true;
}

bool loadSymbolsLocked() {
  if (g_sym.handle != nullptr) {
    return true;
  }
  void* handle = dlopen("libconcord.so", RTLD_NOW | RTLD_GLOBAL);
  if (handle == nullptr) {
    OH_LOG_ERROR(LOG_APP, "dlopen libconcord.so failed: %{public}s", dlerror());
    return false;
  }
  g_sym.start = reinterpret_cast<ConcordStartFn>(dlsym(handle, "concord_start"));
  g_sym.setHost = reinterpret_cast<ConcordSetHostFn>(dlsym(handle, "concord_set_platform_host"));
  g_sym.listen = reinterpret_cast<ConcordListenFn>(dlsym(handle, "concord_listen"));
  g_sym.listenStop = reinterpret_cast<ConcordListenStopFn>(dlsym(handle, "concord_listen_stop"));
  g_sym.adoptFd = reinterpret_cast<ConcordAdoptFdFn>(dlsym(handle, "concord_adopt_fd"));
  g_sym.openCallback = reinterpret_cast<ConcordOpenCbFn>(dlsym(handle, "concord_open_callback"));
  g_sym.send = reinterpret_cast<ConcordSendFn>(dlsym(handle, "concord_send"));
  g_sym.close = reinterpret_cast<ConcordCloseFn>(dlsym(handle, "concord_close"));
  if (!g_sym.start || !g_sym.setHost || !g_sym.listen || !g_sym.listenStop ||
      !g_sym.adoptFd || !g_sym.openCallback || !g_sym.send || !g_sym.close) {
    OH_LOG_ERROR(LOG_APP, "missing expected symbols in libconcord.so");
    return false;
  }
  g_sym.handle = handle;
  return true;
}

bool sendInternalJsonLocked(const std::string& json) {
  if (g_internalSession == 0 || g_sym.send == nullptr) {
    return false;
  }
  const int32_t rc = g_sym.send(
      g_internalSession,
      reinterpret_cast<const uint8_t*>(json.data()),
      json.size());
  return rc != 0;
}

void writeReadyFile(const std::string& ctlPath) {
  if (ctlPath.empty()) {
    return;
  }
  const int fd = open(ctlPath.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0600);
  if (fd >= 0) {
    const char msg[] = "ready\n";
    (void)write(fd, msg, sizeof(msg) - 1);
    close(fd);
  }
}

std::string getStringArg(napi_env env, napi_value value) {
  size_t length = 0;
  napi_get_value_string_utf8(env, value, nullptr, 0, &length);
  std::string out(length, '\0');
  if (length > 0) {
    napi_get_value_string_utf8(env, value, out.data(), length + 1, &length);
  }
  return out;
}

napi_value makeInt32(napi_env env, int32_t value) {
  napi_value out = nullptr;
  napi_create_int32(env, value, &out);
  return out;
}

napi_value makeBool(napi_env env, bool value) {
  napi_value out = nullptr;
  napi_get_boolean(env, value, &out);
  return out;
}

napi_value makeString(napi_env env, const std::string& value) {
  napi_value out = nullptr;
  napi_create_string_utf8(env, value.c_str(), value.size(), &out);
  return out;
}

void closeFdReceiverLocked() {
  if (g_fdListenSock >= 0) {
    close(g_fdListenSock);
    g_fdListenSock = -1;
  }
  if (!g_fdSockPath.empty()) {
    unlink(g_fdSockPath.c_str());
    g_fdSockPath.clear();
  }
}

napi_value startCoreNapi(napi_env env, napi_callback_info info) {
  size_t argc = 3;
  napi_value argv[3] = {nullptr};
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  if (argc < 3) {
    return makeInt32(env, -2);
  }
  const std::string socketPath = getStringArg(env, argv[0]);
  const std::string token = getStringArg(env, argv[1]);
  const std::string ctlPath = getStringArg(env, argv[2]);

  std::lock_guard<std::mutex> lock(g_mutex);
  if (g_listening) {
    writeReadyFile(ctlPath);
    return makeInt32(env, 0);
  }
  if (g_listenStopped) {
    return makeInt32(env, -7);
  }
  if (!loadSymbolsLocked()) {
    return makeInt32(env, -10);
  }
  if (!g_coreStarted) {
    const int32_t rc = g_sym.start();
    if (rc != 0) {
      OH_LOG_ERROR(LOG_APP, "concord_start failed: %{public}d", rc);
      return makeInt32(env, rc);
    }
    // Non-null struct with null protect callback marks all sockets protected.
    const ConcordOhosHost host = {nullptr, nullptr, nullptr};
    g_sym.setHost(&host);
    g_internalSession = g_sym.openCallback(noopDeliver, nullptr, nullptr);
    const std::string hello =
        R"({"jsonrpc":"2.0","id":1,"method":"core.hello","params":{"protocol":{"min":1,"max":1},"client":{"name":"flclash-ohos-bridge","version":"1"}}})";
    sendInternalJsonLocked(hello);
    g_coreStarted = true;
  }
  const int32_t listenRc = g_sym.listen(socketPath.c_str(), token.c_str());
  if (listenRc == 0) {
    g_listening = true;
    g_socketPath = socketPath;
    g_token = token;
    g_ctlPath = ctlPath;
    writeReadyFile(ctlPath);
    return makeInt32(env, 0);
  }
  if (listenRc == -4) {
    g_listening = true;
    writeReadyFile(g_ctlPath);
    return makeInt32(env, 0);
  }
  OH_LOG_ERROR(LOG_APP, "concord_listen failed: %{public}d", listenRc);
  return makeInt32(env, listenRc);
}

napi_value getListenInfoNapi(napi_env env, napi_callback_info) {
  std::lock_guard<std::mutex> lock(g_mutex);
  napi_value obj = nullptr;
  napi_create_object(env, &obj);
  napi_set_named_property(env, obj, "active", makeBool(env, g_listening));
  napi_set_named_property(env, obj, "socketPath", makeString(env, g_socketPath));
  napi_set_named_property(env, obj, "token", makeString(env, g_token));
  napi_set_named_property(env, obj, "ctlPath", makeString(env, g_ctlPath));
  return obj;
}

napi_value stopCoreNapi(napi_env env, napi_callback_info) {
  std::lock_guard<std::mutex> lock(g_mutex);
  if (g_listening && g_sym.listenStop != nullptr) {
    g_sym.listenStop();
    g_listening = false;
    g_listenStopped = true;
  }
  if (g_internalSession != 0 && g_sym.close != nullptr) {
    g_sym.close(g_internalSession);
    g_internalSession = 0;
  }
  napi_value undef = nullptr;
  napi_get_undefined(env, &undef);
  return undef;
}

napi_value releaseMemoryNapi(napi_env env, napi_callback_info) {
  std::lock_guard<std::mutex> lock(g_mutex);
  const uint64_t id = ++g_internalReqId;
  const std::string req =
      std::string(R"({"jsonrpc":"2.0","id":)") + std::to_string(id) +
      R"(,"method":"core.releaseMemory"})";
  return makeBool(env, sendInternalJsonLocked(req));
}

napi_value stopTunNapi(napi_env env, napi_callback_info) {
  std::lock_guard<std::mutex> lock(g_mutex);
  const uint64_t id = ++g_internalReqId;
  const std::string req =
      std::string(R"({"jsonrpc":"2.0","id":)") + std::to_string(id) +
      R"(,"method":"tun.stop","params":{}})";
  return makeBool(env, sendInternalJsonLocked(req));
}

napi_value prepareFdReceiverNapi(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value argv[1] = {nullptr};
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  if (argc < 1) {
    return makeInt32(env, -2);
  }
  const std::string path = getStringArg(env, argv[0]);
  sockaddr_un addr{};
  if (path.empty() || path.size() >= sizeof(addr.sun_path)) {
    return makeInt32(env, -3);
  }

  std::lock_guard<std::mutex> lock(g_fdMutex);
  closeFdReceiverLocked();
  g_fdCancelled.store(false);
  unlink(path.c_str());

  const int sock = socket(AF_UNIX, SOCK_STREAM, 0);
  if (sock < 0) {
    return makeInt32(env, -errno);
  }
  addr.sun_family = AF_UNIX;
  std::memcpy(addr.sun_path, path.c_str(), path.size() + 1);
  if (bind(sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) != 0) {
    const int err = errno;
    close(sock);
    return makeInt32(env, -err);
  }
  chmod(path.c_str(), 0600);
  if (listen(sock, 1) != 0) {
    const int err = errno;
    close(sock);
    unlink(path.c_str());
    return makeInt32(env, -err);
  }
  g_fdListenSock = sock;
  g_fdSockPath = path;
  return makeInt32(env, 0);
}

struct WaitFdWork {
  napi_async_work work = nullptr;
  napi_deferred deferred = nullptr;
  int32_t timeoutMs = 30000;
  int64_t adoptedHandle = 0;
  int32_t errorCode = 0;
};

int recvFdFromClient(int clientSock) {
  char byte = 0;
  struct iovec iov = {&byte, 1};
  char control[CMSG_SPACE(sizeof(int))] = {0};
  struct msghdr msg{};
  msg.msg_iov = &iov;
  msg.msg_iovlen = 1;
  msg.msg_control = control;
  msg.msg_controllen = sizeof(control);
  const ssize_t n = recvmsg(clientSock, &msg, 0);
  if (n <= 0) {
    return -1;
  }
  for (struct cmsghdr* cmsg = CMSG_FIRSTHDR(&msg); cmsg != nullptr;
       cmsg = CMSG_NXTHDR(&msg, cmsg)) {
    if (cmsg->cmsg_level == SOL_SOCKET && cmsg->cmsg_type == SCM_RIGHTS) {
      int fd = -1;
      std::memcpy(&fd, CMSG_DATA(cmsg), sizeof(fd));
      return fd;
    }
  }
  return -1;
}

void executeWaitFd(napi_env, void* data) {
  auto* ctx = static_cast<WaitFdWork*>(data);
  int listenSock = -1;
  {
    std::lock_guard<std::mutex> lock(g_fdMutex);
    listenSock = g_fdListenSock;
  }
  if (listenSock < 0) {
    ctx->errorCode = -1;
    return;
  }
  int remaining = ctx->timeoutMs;
  while (remaining > 0 && !g_fdCancelled.load()) {
    struct pollfd pfd{};
    pfd.fd = listenSock;
    pfd.events = POLLIN;
    const int slice = remaining > 200 ? 200 : remaining;
    const int rc = poll(&pfd, 1, slice);
    if (rc > 0 && (pfd.revents & POLLIN)) {
      const int client = accept(listenSock, nullptr, nullptr);
      if (client < 0) {
        ctx->errorCode = -errno;
        break;
      }
      const int tunFd = recvFdFromClient(client);
      close(client);
      if (tunFd < 0) {
        ctx->errorCode = -2;
        break;
      }
      std::lock_guard<std::mutex> lock(g_mutex);
      if (!loadSymbolsLocked() || !g_coreStarted) {
        close(tunFd);
        ctx->errorCode = -3;
        break;
      }
      const uint64_t handle = g_sym.adoptFd(tunFd);
      ctx->adoptedHandle = static_cast<int64_t>(handle);
      break;
    }
    if (rc < 0 && errno != EINTR) {
      ctx->errorCode = -errno;
      break;
    }
    remaining -= slice;
  }
  std::lock_guard<std::mutex> lock(g_fdMutex);
  closeFdReceiverLocked();
  if (ctx->adoptedHandle <= 0 && ctx->errorCode == 0) {
    ctx->errorCode = g_fdCancelled.load() ? -4 : -ETIMEDOUT;
  }
}

void completeWaitFd(napi_env env, napi_status, void* data) {
  auto* ctx = static_cast<WaitFdWork*>(data);
  if (ctx->adoptedHandle > 0) {
    napi_value result = nullptr;
    napi_create_int64(env, ctx->adoptedHandle, &result);
    napi_resolve_deferred(env, ctx->deferred, result);
  } else {
    napi_value msg = makeString(
        env,
        std::string("waitForAdoptedFd failed: ") + std::to_string(ctx->errorCode));
    napi_value err = nullptr;
    napi_create_error(env, nullptr, msg, &err);
    napi_reject_deferred(env, ctx->deferred, err);
  }
  napi_delete_async_work(env, ctx->work);
  delete ctx;
}

napi_value waitForAdoptedFdNapi(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value argv[1] = {nullptr};
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  int32_t timeoutMs = 30000;
  if (argc >= 1) {
    napi_get_value_int32(env, argv[0], &timeoutMs);
  }
  auto* ctx = new WaitFdWork();
  ctx->timeoutMs = timeoutMs > 0 ? timeoutMs : 30000;
  napi_value promise = nullptr;
  napi_create_promise(env, &ctx->deferred, &promise);
  napi_value resource = makeString(env, "waitForAdoptedFd");
  napi_create_async_work(
      env, nullptr, resource, executeWaitFd, completeWaitFd, ctx, &ctx->work);
  napi_queue_async_work(env, ctx->work);
  return promise;
}

napi_value cancelFdReceiverNapi(napi_env env, napi_callback_info) {
  g_fdCancelled.store(true);
  std::lock_guard<std::mutex> lock(g_fdMutex);
  closeFdReceiverLocked();
  napi_value undef = nullptr;
  napi_get_undefined(env, &undef);
  return undef;
}

napi_value sendTunFdNapi(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value argv[2] = {nullptr};
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
  if (argc < 2) {
    return makeInt32(env, -2);
  }
  const std::string path = getStringArg(env, argv[0]);
  int32_t tunFd = -1;
  napi_get_value_int32(env, argv[1], &tunFd);
  sockaddr_un addr{};
  if (path.empty() || path.size() >= sizeof(addr.sun_path) || tunFd < 0) {
    return makeInt32(env, -3);
  }
  addr.sun_family = AF_UNIX;
  std::memcpy(addr.sun_path, path.c_str(), path.size() + 1);

  int sock = -1;
  int lastErr = 0;
  for (int i = 0; i < 60; i++) {
    sock = socket(AF_UNIX, SOCK_STREAM, 0);
    if (sock < 0) {
      return makeInt32(env, -errno);
    }
    if (connect(sock, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) == 0) {
      break;
    }
    lastErr = errno;
    close(sock);
    sock = -1;
    usleep(50000);
  }
  if (sock < 0) {
    OH_LOG_ERROR(LOG_APP, "sendTunFd connect failed: %{public}d", lastErr);
    return makeInt32(env, -lastErr);
  }

  char byte = 'F';
  struct iovec iov = {&byte, 1};
  char control[CMSG_SPACE(sizeof(int))] = {0};
  struct msghdr msg{};
  msg.msg_iov = &iov;
  msg.msg_iovlen = 1;
  msg.msg_control = control;
  msg.msg_controllen = sizeof(control);
  struct cmsghdr* cmsg = CMSG_FIRSTHDR(&msg);
  cmsg->cmsg_level = SOL_SOCKET;
  cmsg->cmsg_type = SCM_RIGHTS;
  cmsg->cmsg_len = CMSG_LEN(sizeof(int));
  std::memcpy(CMSG_DATA(cmsg), &tunFd, sizeof(int));

  const ssize_t sent = sendmsg(sock, &msg, 0);
  const int err = sent < 0 ? errno : 0;
  close(sock);
  if (sent <= 0) {
    OH_LOG_ERROR(LOG_APP, "sendTunFd sendmsg failed: %{public}d", err);
    return makeInt32(env, err == 0 ? -1 : -err);
  }
  return makeInt32(env, 0);
}

napi_value init(napi_env env, napi_value exports) {
  napi_property_descriptor desc[] = {
      {"startCore", nullptr, startCoreNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"getListenInfo", nullptr, getListenInfoNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"stopCore", nullptr, stopCoreNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"releaseMemory", nullptr, releaseMemoryNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"stopTun", nullptr, stopTunNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"prepareFdReceiver", nullptr, prepareFdReceiverNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"waitForAdoptedFd", nullptr, waitForAdoptedFdNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"cancelFdReceiver", nullptr, cancelFdReceiverNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"sendTunFd", nullptr, sendTunFdNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
  return exports;
}

napi_module g_module = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = init,
    .nm_modname = "flclash_vpn",
    .nm_priv = nullptr,
    .reserved = {0},
};

}  // namespace

extern "C" __attribute__((constructor)) void registerFlClashVpnModule() {
  napi_module_register(&g_module);
}
