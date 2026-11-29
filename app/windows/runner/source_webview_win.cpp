#include "source_webview_win.h"

#include <Shlwapi.h>
#include <Wincrypt.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <filesystem>
#include <fstream>
#include <functional>
#include <memory>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#if defined(__has_include)
#if __has_include(<WebView2.h>) && __has_include(<wil/com.h>)
#define INKBOX_HAS_WEBVIEW2 1
#include <WebView2.h>
#include <wil/com.h>
#endif
#endif

namespace {

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  int len = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
  if (len <= 0) return L"";
  std::wstring out(len - 1, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, out.data(), len);
  return out;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return "";
  int len = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), -1, nullptr, 0, nullptr, nullptr);
  if (len <= 0) return "";
  std::string out(len - 1, '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), -1, out.data(), len, nullptr, nullptr);
  return out;
}

std::wstring GetInkBoxLocalAppDataDir() {
  wchar_t path[MAX_PATH] = {0};
  DWORD len = GetEnvironmentVariableW(L"LOCALAPPDATA", path, MAX_PATH);
  std::filesystem::path base = (len > 0 && len < MAX_PATH)
                                   ? std::filesystem::path(path)
                                   : std::filesystem::temp_directory_path();
  std::filesystem::path root = base / L"InkBox";
  std::error_code ec;
  std::filesystem::create_directories(root, ec);
  return root.wstring();
}

bool IsValidHexKey(const std::string& key) {
  if (key.size() != 64) return false;
  for (unsigned char c : key) {
    if (!std::isxdigit(c)) return false;
  }
  return true;
}

std::string ExtractHttpsHost(const std::string& url) {
  if (url.rfind("https://", 0) != 0) return "";
  auto host_start = std::string("https://").size();
  auto host_end = url.find_first_of(":/?#", host_start);
  std::string host = (host_end == std::string::npos)
                         ? url.substr(host_start)
                         : url.substr(host_start, host_end - host_start);
  std::transform(host.begin(), host.end(), host.begin(),
                 [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
  if (host.empty() || host.find('@') != std::string::npos) return "";
  return host;
}

bool IsAccountCookieAllowed(const std::string& raw) {
  auto eq = raw.find('=');
  if (eq == std::string::npos || eq == 0) return false;
  std::string name = raw.substr(0, eq);
  while (!name.empty() && std::isspace(static_cast<unsigned char>(name.front()))) name.erase(0, 1);
  while (!name.empty() && std::isspace(static_cast<unsigned char>(name.back()))) name.pop_back();
  std::transform(name.begin(), name.end(), name.begin(),
                 [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
  if (name.empty()) return false;
  if (name.rfind("cf_", 0) == 0 || name.rfind("__cf", 0) == 0 || name.rfind("cf-", 0) == 0) {
    return false;
  }
  return true;
}

std::string HexEncode(const BYTE* data, DWORD len) {
  static constexpr char kHex[] = "0123456789abcdef";
  std::string out;
  out.reserve(len * 2);
  for (DWORD i = 0; i < len; ++i) {
    out.push_back(kHex[(data[i] >> 4) & 0xf]);
    out.push_back(kHex[data[i] & 0xf]);
  }
  return out;
}

std::vector<BYTE> HexDecode(const std::string& hex) {
  std::vector<BYTE> out;
  if (hex.size() % 2 != 0) return out;
  out.reserve(hex.size() / 2);
  for (size_t i = 0; i < hex.size(); i += 2) {
    auto nibble = [](char c) -> int {
      if (c >= '0' && c <= '9') return c - '0';
      if (c >= 'a' && c <= 'f') return c - 'a' + 10;
      if (c >= 'A' && c <= 'F') return c - 'A' + 10;
      return -1;
    };
    int hi = nibble(hex[i]);
    int lo = nibble(hex[i + 1]);
    if (hi < 0 || lo < 0) return {};
    out.push_back(static_cast<BYTE>((hi << 4) | lo));
  }
  return out;
}

// DPAPI-backed secret storage for dev.inkbox/platform saveSecret/readSecret/deleteSecret on Windows.
bool SaveDpapiSecret(const std::string& key, const std::string& value) {
  if (key.empty() || key.find("..") != std::string::npos || key.find('/') != std::string::npos ||
      key.find('\\') != std::string::npos) {
    return false;
  }
  DATA_BLOB in_blob{};
  in_blob.pbData = reinterpret_cast<BYTE*>(const_cast<char*>(value.data()));
  in_blob.cbData = static_cast<DWORD>(value.size());
  DATA_BLOB out_blob{};
  if (!CryptProtectData(&in_blob, L"InkBoxSecret", nullptr, nullptr, nullptr,
                        CRYPTPROTECT_UI_FORBIDDEN, &out_blob)) {
    return false;
  }
  std::string encoded = HexEncode(out_blob.pbData, out_blob.cbData);
  LocalFree(out_blob.pbData);

  std::filesystem::path dir = std::filesystem::path(GetInkBoxLocalAppDataDir()) / L"secrets";
  std::error_code ec;
  std::filesystem::create_directories(dir, ec);
  std::filesystem::path file = dir / (Utf8ToWide(key) + L".bin");
  std::ofstream ofs(file, std::ios::binary | std::ios::trunc);
  if (!ofs) return false;
  ofs.write(encoded.data(), static_cast<std::streamsize>(encoded.size()));
  return ofs.good();
}

bool ReadDpapiSecret(const std::string& key, std::string* out_value) {
  if (key.empty() || key.find("..") != std::string::npos || key.find('/') != std::string::npos ||
      key.find('\\') != std::string::npos) {
    return false;
  }
  std::filesystem::path file =
      std::filesystem::path(GetInkBoxLocalAppDataDir()) / L"secrets" / (Utf8ToWide(key) + L".bin");
  std::ifstream ifs(file, std::ios::binary);
  if (!ifs) return false;
  std::ostringstream ss;
  ss << ifs.rdbuf();
  std::vector<BYTE> raw = HexDecode(ss.str());
  if (raw.empty()) return false;

  DATA_BLOB in_blob{};
  in_blob.pbData = raw.data();
  in_blob.cbData = static_cast<DWORD>(raw.size());
  DATA_BLOB out_blob{};
  if (!CryptUnprotectData(&in_blob, nullptr, nullptr, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &out_blob)) {
    return false;
  }
  out_value->assign(reinterpret_cast<const char*>(out_blob.pbData), out_blob.cbData);
  LocalFree(out_blob.pbData);
  return true;
}

void DeleteDpapiSecret(const std::string& key) {
  if (key.empty() || key.find("..") != std::string::npos || key.find('/') != std::string::npos ||
      key.find('\\') != std::string::npos) {
    return;
  }
  std::filesystem::path file =
      std::filesystem::path(GetInkBoxLocalAppDataDir()) / L"secrets" / (Utf8ToWide(key) + L".bin");
  std::error_code ec;
  std::filesystem::remove(file, ec);
}

std::string UnquoteJsStringResult(const std::wstring& json_result) {
  std::string utf8 = WideToUtf8(json_result);
  if (utf8 == "null" || utf8.empty()) return "";
  if (utf8.size() >= 2 && utf8.front() == '"' && utf8.back() == '"') {
    std::string out;
    out.reserve(utf8.size());
    for (size_t i = 1; i + 1 < utf8.size(); ++i) {
      if (utf8[i] == '\\' && i + 1 < utf8.size() - 1) {
        char next = utf8[++i];
        switch (next) {
          case 'n': out.push_back('\n'); break;
          case 'r': out.push_back('\r'); break;
          case 't': out.push_back('\t'); break;
          case '"': out.push_back('"'); break;
          case '\\': out.push_back('\\'); break;
          case '/': out.push_back('/'); break;
          default: out.push_back(next); break;
        }
      } else {
        out.push_back(utf8[i]);
      }
    }
    return out;
  }
  return utf8;
}

std::string EscapeJsonString(const std::string& input) {
  std::string out = "\"";
  for (unsigned char c : input) {
    switch (c) {
      case '"': out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\b': out += "\\b"; break;
      case '\f': out += "\\f"; break;
      case '\n': out += "\\n"; break;
      case '\r': out += "\\r"; break;
      case '\t': out += "\\t"; break;
      default:
        if (c < 0x20) {
          char buf[8];
          snprintf(buf, sizeof(buf), "\\u%04x", c);
          out += buf;
        } else {
          out.push_back(static_cast<char>(c));
        }
        break;
    }
  }
  out.push_back('"');
  return out;
}

#ifdef INKBOX_HAS_WEBVIEW2
wil::com_ptr<IStream> CreateUtf8Stream(const std::string& content) {
  wil::com_ptr<IStream> stream;
  HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE, content.size());
  if (mem) {
    void* ptr = GlobalLock(mem);
    if (ptr) {
      if (!content.empty()) memcpy(ptr, content.data(), content.size());
      GlobalUnlock(mem);
    }
    if (FAILED(CreateStreamOnHGlobal(mem, TRUE, &stream))) {
      GlobalFree(mem);
    }
  }
  return stream;
}
#endif

}  // namespace

class SourceWebViewWinHost::Impl {
 public:
  Impl(HWND hwnd, flutter::BinaryMessenger* messenger)
      : hwnd_(hwnd), messenger_(messenger) {
    site_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger_, "inkbox/source_site",
        &flutter::StandardMethodCodec::GetInstance());
    script_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger_, "inkbox/source_script",
        &flutter::StandardMethodCodec::GetInstance());
    platform_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger_, "dev.inkbox/platform",
        &flutter::StandardMethodCodec::GetInstance());

    site_channel_->SetMethodCallHandler(
        [this](const auto& call, auto result) { HandleSiteCall(call, std::move(result)); });
    script_channel_->SetMethodCallHandler(
        [this](const auto& call, auto result) { HandleScriptCall(call, std::move(result)); });
    platform_channel_->SetMethodCallHandler(
        [this](const auto& call, auto result) { HandlePlatformCall(call, std::move(result)); });
  }

  ~Impl() { Close(); }

  void OnParentMovedOrResized() {
#ifdef INKBOX_HAS_WEBVIEW2
    for (auto& [id, inst] : floating_views_) {
      if (inst && inst->controller) {
        inst->controller->NotifyParentWindowPositionChanged();
      }
    }
#endif
  }

  void Close() {
    if (site_channel_) site_channel_->SetMethodCallHandler(nullptr);
    if (script_channel_) script_channel_->SetMethodCallHandler(nullptr);
    if (platform_channel_) platform_channel_->SetMethodCallHandler(nullptr);
#ifdef INKBOX_HAS_WEBVIEW2
    for (auto& [id, inst] : floating_views_) {
      if (inst && inst->controller) inst->controller->Close();
    }
    floating_views_.clear();
    for (auto& [id, inst] : headless_views_) {
      if (inst && inst->controller) inst->controller->Close();
    }
    headless_views_.clear();
    cookie_hosts_.clear();
    env_cache_.clear();
#endif
  }

 private:
#ifdef INKBOX_HAS_WEBVIEW2
  // Referencing autobcb/webview_win_floating: map separate ICoreWebView2Environment per source
  // userDataFolder so every book source has truly isolated cookies, localStorage, and cache.
  struct WebView2Instance {
    int id = 0;
    std::string source_key;
    wil::com_ptr<ICoreWebView2Controller> controller;
    wil::com_ptr<ICoreWebView2> webview;
    RECT bounds{0, 0, 0, 0};
    bool visible = false;
  };

  void EnsureEnvironment(
      const std::wstring& folder_key,
      std::function<void(HRESULT, ICoreWebView2Environment*)> callback) {
    auto it = env_cache_.find(folder_key);
    if (it != env_cache_.end() && it->second) {
      callback(S_OK, it->second.get());
      return;
    }
    std::filesystem::path data_dir =
        std::filesystem::path(GetInkBoxLocalAppDataDir()) / L"WebView2" / folder_key;
    std::error_code ec;
    std::filesystem::create_directories(data_dir, ec);
    CreateCoreWebView2EnvironmentWithOptions(
        nullptr, data_dir.c_str(), nullptr,
        Microsoft::WRL::Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
            [this, folder_key, callback](HRESULT hr, ICoreWebView2Environment* env) -> HRESULT {
              if (SUCCEEDED(hr) && env != nullptr) {
                env_cache_[folder_key] = env;
              }
              callback(hr, env);
              return S_OK;
            })
            .Get());
  }

  void ApplyCookies(
      ICoreWebView2* webview, const std::string& url,
      const std::vector<std::string>& cookies, std::function<void()> done,
      bool account_only = false) {
    wil::com_ptr<ICoreWebView2_2> wv2;
    if (!webview || FAILED(webview->QueryInterface(IID_PPV_ARGS(&wv2))) || !wv2) {
      done();
      return;
    }
    wil::com_ptr<ICoreWebView2CookieManager> manager;
    if (FAILED(wv2->get_CookieManager(&manager)) || !manager) {
      done();
      return;
    }
    std::string host = ExtractHttpsHost(url);
    if (!host.empty()) {
      for (const auto& entry : cookies) {
        if (account_only && !IsAccountCookieAllowed(entry)) continue;
        auto eq = entry.find('=');
        if (eq == std::string::npos || eq == 0) continue;
        std::string name = entry.substr(0, eq);
        std::string val = entry.substr(eq + 1);
        auto semi = val.find(';');
        if (semi != std::string::npos) val = val.substr(0, semi);
        wil::com_ptr<ICoreWebView2Cookie> cookie;
        if (SUCCEEDED(manager->CreateCookie(Utf8ToWide(name).c_str(), Utf8ToWide(val).c_str(),
                                            Utf8ToWide(host).c_str(), L"/", &cookie)) &&
            cookie) {
          manager->AddOrUpdateCookie(cookie.get());
        }
      }
    }
    done();
  }

  void ExtractCookies(
      ICoreWebView2* webview, const std::string& url,
      std::function<void(const std::string&)> callback,
      bool account_only = false) {
    wil::com_ptr<ICoreWebView2_2> wv2;
    if (!webview || FAILED(webview->QueryInterface(IID_PPV_ARGS(&wv2))) || !wv2) {
      callback("");
      return;
    }
    wil::com_ptr<ICoreWebView2CookieManager> manager;
    if (FAILED(wv2->get_CookieManager(&manager)) || !manager) {
      callback("");
      return;
    }
    manager->GetCookies(
        Utf8ToWide(url).c_str(),
        Microsoft::WRL::Callback<ICoreWebView2GetCookiesCompletedHandler>(
            [callback, account_only](HRESULT hr, ICoreWebView2CookieList* list) -> HRESULT {
              if (FAILED(hr) || !list) {
                callback("");
                return S_OK;
              }
              UINT count = 0;
              list->get_Count(&count);
              std::ostringstream out;
              for (UINT i = 0; i < count; ++i) {
                wil::com_ptr<ICoreWebView2Cookie> cookie;
                if (SUCCEEDED(list->GetValueAtIndex(i, &cookie)) && cookie) {
                  wil::unique_cotaskmem_string name;
                  wil::unique_cotaskmem_string value;
                  cookie->get_Name(&name);
                  cookie->get_Value(&value);
                  if (name && value) {
                    std::string pair = WideToUtf8(name.get()) + "=" + WideToUtf8(value.get());
                    if (account_only && !IsAccountCookieAllowed(pair)) continue;
                    if (out.tellp() > 0) out << "; ";
                    out << pair;
                  }
                }
              }
              callback(out.str());
              return S_OK;
            })
            .Get());
  }

  void EnsureCookieHost(
      const std::string& key,
      std::function<void(ICoreWebView2*)> callback) {
    auto it = cookie_hosts_.find(key);
    if (it != cookie_hosts_.end() && it->second && it->second->webview) {
      callback(it->second->webview.get());
      return;
    }
    std::wstring folder = L"sources\\" + Utf8ToWide(key);
    EnsureEnvironment(folder, [this, key, callback](HRESULT hr, ICoreWebView2Environment* env) {
      if (FAILED(hr) || !env) {
        callback(nullptr);
        return;
      }
      env->CreateCoreWebView2Controller(
          hwnd_,
          Microsoft::WRL::Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
              [this, key, callback](HRESULT chr, ICoreWebView2Controller* controller) -> HRESULT {
                if (FAILED(chr) || !controller) {
                  callback(nullptr);
                  return S_OK;
                }
                controller->put_IsVisible(FALSE);
                auto inst = std::make_unique<WebView2Instance>();
                inst->source_key = key;
                inst->controller = controller;
                controller->get_CoreWebView2(&inst->webview);
                auto* raw = inst->webview.get();
                cookie_hosts_[key] = std::move(inst);
                callback(raw);
                return S_OK;
              })
              .Get());
    });
  }

  std::unordered_map<std::wstring, wil::com_ptr<ICoreWebView2Environment>> env_cache_;
  std::unordered_map<int, std::unique_ptr<WebView2Instance>> floating_views_;
  std::unordered_map<std::string, std::unique_ptr<WebView2Instance>> headless_views_;
  std::unordered_map<std::string, std::unique_ptr<WebView2Instance>> cookie_hosts_;
  std::unordered_map<std::string, std::unordered_set<std::string>> account_origins_;
  std::atomic<int> next_view_id_{1};
#endif

  void HandlePlatformCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    auto getStr = [&](const char* k) -> std::string {
      if (!args) return "";
      auto it = args->find(flutter::EncodableValue(k));
      if (it == args->end()) return "";
      if (const auto* s = std::get_if<std::string>(&it->second)) return *s;
      return "";
    };
    const std::string method = call.method_name();
    if (method == "saveSecret") {
      if (!args) {
        result->Error("invalid", "Expected argument map");
        return;
      }
      if (SaveDpapiSecret(getStr("key"), getStr("value"))) {
        result->Success();
      } else {
        result->Error("io", "Failed to save Windows DPAPI secret");
      }
    } else if (method == "readSecret") {
      std::string out;
      if (ReadDpapiSecret(getStr("key"), &out)) {
        result->Success(flutter::EncodableValue(out));
      } else {
        result->Success(flutter::EncodableValue());
      }
    } else if (method == "deleteSecret") {
      DeleteDpapiSecret(getStr("key"));
      result->Success();
    } else {
      result->NotImplemented();
    }
  }

  void HandleSiteCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
#ifndef INKBOX_HAS_WEBVIEW2
    result->Error("unavailable", "Microsoft Edge WebView2 SDK not built into runner");
#else
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    auto getStr = [&](const char* k) -> std::string {
      if (!args) return "";
      auto it = args->find(flutter::EncodableValue(k));
      if (it == args->end()) return "";
      if (const auto* s = std::get_if<std::string>(&it->second)) return *s;
      return "";
    };
    auto getInt = [&](const char* k, int def = 0) -> int {
      if (!args) return def;
      auto it = args->find(flutter::EncodableValue(k));
      if (it == args->end()) return def;
      if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
      if (const auto* v = std::get_if<int64_t>(&it->second)) return static_cast<int>(*v);
      return def;
    };
    auto getBool = [&](const char* k, bool def = false) -> bool {
      if (!args) return def;
      auto it = args->find(flutter::EncodableValue(k));
      if (it == args->end()) return def;
      if (const auto* b = std::get_if<bool>(&it->second)) return *b;
      return def;
    };

    const std::string method = call.method_name();
    if (method == "createFloating") {
      std::string key = getStr("key");
      if (!IsValidHexKey(key)) {
        result->Error("invalid", "Invalid session key");
        return;
      }
      int id = next_view_id_++;
      auto inst = std::make_unique<WebView2Instance>();
      inst->id = id;
      inst->source_key = key;
      floating_views_[id] = std::move(inst);
      std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> shared_res(std::move(result));
      std::wstring folder = L"sources\\" + Utf8ToWide(key);
      EnsureEnvironment(folder, [this, id, shared_res](HRESULT hr, ICoreWebView2Environment* env) {
        if (FAILED(hr) || !env) {
          floating_views_.erase(id);
          shared_res->Error("unavailable", "WebView2 environment failed");
          return;
        }
        env->CreateCoreWebView2Controller(
            hwnd_,
            Microsoft::WRL::Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                [this, id, shared_res](HRESULT chr, ICoreWebView2Controller* controller) -> HRESULT {
                  auto it = floating_views_.find(id);
                  if (it == floating_views_.end()) {
                    if (controller) controller->Close();
                    return S_OK;
                  }
                  if (FAILED(chr) || !controller) {
                    floating_views_.erase(it);
                    shared_res->Error("unavailable", "WebView2 controller creation failed");
                    return S_OK;
                  }
                  it->second->controller = controller;
                  controller->get_CoreWebView2(&it->second->webview);
                  controller->put_IsVisible(FALSE);
                  WireFloatingEvents(id, it->second->webview.get());
                  shared_res->Success(flutter::EncodableValue(id));
                  return S_OK;
                })
                .Get());
      });
      return;
    }

    if (method == "accountCookies" || method == "updateAccount") {
      std::string key = getStr("key");
      if (!IsValidHexKey(key)) {
        result->Error("invalid", "Invalid session key");
        return;
      }
      std::string url = getStr("url");
      std::string host = ExtractHttpsHost(url);
      auto& origins = account_origins_[key];
      if (host.empty() || origins.find("https://" + host) == origins.end()) {
        result->Success(flutter::EncodableValue());
        return;
      }
      std::vector<std::string> values;
      if (args) {
        auto vit = args->find(flutter::EncodableValue("values"));
        if (vit != args->end()) {
          if (const auto* list = std::get_if<flutter::EncodableList>(&vit->second)) {
            for (const auto& elem : *list) {
              if (const auto* cs = std::get_if<std::string>(&elem)) values.push_back(*cs);
            }
          }
        }
      }
      std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> shared_res(std::move(result));
      EnsureCookieHost(key, [this, method, url, values, shared_res](ICoreWebView2* wv) {
        if (!wv) {
          shared_res->Error("unavailable", "WebView2 unavailable");
          return;
        }
        if (method == "accountCookies") {
          ExtractCookies(wv, url, [shared_res](const std::string& cookies) {
            shared_res->Success(flutter::EncodableValue(cookies));
          }, /*account_only=*/true);
        } else {
          ApplyCookies(wv, url, values, [shared_res]() {
            shared_res->Success(flutter::EncodableValue());
          }, /*account_only=*/true);
        }
      });
      return;
    }

    int view_id = getInt("viewId");
    if (method == "destroyFloating") {
      auto it = floating_views_.find(view_id);
      if (it != floating_views_.end()) {
        if (it->second && it->second->controller) it->second->controller->Close();
        floating_views_.erase(it);
      }
      result->Success();
      return;
    }

    if (method == "setBounds") {
      auto it = floating_views_.find(view_id);
      if (it == floating_views_.end() || !it->second->controller) {
        result->Success();
        return;
      }
      RECT rect{getInt("left"), getInt("top"), getInt("right"), getInt("bottom")};
      it->second->bounds = rect;
      it->second->controller->put_Bounds(rect);
      result->Success();
      return;
    }

    if (method == "setVisible") {
      auto it = floating_views_.find(view_id);
      if (it != floating_views_.end() && it->second->controller) {
        bool vis = getBool("visible");
        it->second->visible = vis;
        it->second->controller->put_IsVisible(vis ? TRUE : FALSE);
      }
      result->Success();
      return;
    }

    if (method == "loadUrl" || method == "loadHtml") {
      auto it = floating_views_.find(view_id);
      if (it == floating_views_.end() || !it->second->webview) {
        result->Error("invalid", "Floating WebView2 not found");
        return;
      }
      auto* wv = it->second->webview.get();
      std::string url = getStr("url");
      std::string host = ExtractHttpsHost(url);
      if (!host.empty()) {
        account_origins_[it->second->source_key].insert("https://" + host);
      }
      std::string html = getStr("html");
      std::string ua = getStr("userAgent");
      if (!ua.empty()) {
        wil::com_ptr<ICoreWebView2Settings> settings;
        if (SUCCEEDED(wv->get_Settings(&settings)) && settings) {
          wil::com_ptr<ICoreWebView2Settings2> s2;
          if (SUCCEEDED(settings->QueryInterface(IID_PPV_ARGS(&s2))) && s2) {
            s2->put_UserAgent(Utf8ToWide(ua).c_str());
          }
        }
      }
      std::vector<std::string> seed_cookies;
      if (args) {
        auto cit = args->find(flutter::EncodableValue("seedCookies"));
        if (cit != args->end()) {
          if (const auto* list = std::get_if<flutter::EncodableList>(&cit->second)) {
            for (const auto& elem : *list) {
              if (const auto* cs = std::get_if<std::string>(&elem)) seed_cookies.push_back(*cs);
            }
          }
        }
      }
      ApplyCookies(wv, url, seed_cookies, [wv, method, url, html]() {
        if (method == "loadHtml") {
          wv->NavigateToString(Utf8ToWide(html).c_str());
        } else {
          wv->Navigate(Utf8ToWide(url).c_str());
        }
      });
      result->Success();
      return;
    }

    if (method == "goBack" || method == "goForward" || method == "reload") {
      auto it = floating_views_.find(view_id);
      if (it != floating_views_.end() && it->second->webview) {
        if (method == "goBack") it->second->webview->GoBack();
        else if (method == "goForward") it->second->webview->GoForward();
        else it->second->webview->Reload();
      }
      result->Success();
      return;
    }

    if (method == "evalJs") {
      auto it = floating_views_.find(view_id);
      if (it == floating_views_.end() || !it->second->webview) {
        result->Error("invalid", "Floating WebView2 not found");
        return;
      }
      std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> shared_res(std::move(result));
      it->second->webview->ExecuteScript(
          Utf8ToWide(getStr("script")).c_str(),
          Microsoft::WRL::Callback<ICoreWebView2ExecuteScriptCompletedHandler>(
              [shared_res](HRESULT hr, LPCWSTR res) -> HRESULT {
                if (FAILED(hr) || !res) {
                  shared_res->Success(flutter::EncodableValue());
                } else {
                  shared_res->Success(flutter::EncodableValue(UnquoteJsStringResult(res)));
                }
                return S_OK;
              })
              .Get());
      return;
    }

    if (method == "getFloatingCookies") {
      auto it = floating_views_.find(view_id);
      if (it == floating_views_.end() || !it->second->webview) {
        result->Success(flutter::EncodableValue(""));
        return;
      }
      std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> shared_res(std::move(result));
      ExtractCookies(it->second->webview.get(), getStr("url"), [shared_res](const std::string& cookies) {
        shared_res->Success(flutter::EncodableValue(cookies));
      });
      return;
    }

    if (method == "clear") {
      std::string key = getStr("key");
      if (!IsValidHexKey(key)) {
        result->Error("invalid", "Invalid session key");
        return;
      }
      account_origins_.erase(key);
      auto host_it = cookie_hosts_.find(key);
      if (host_it != cookie_hosts_.end()) {
        if (host_it->second && host_it->second->controller) host_it->second->controller->Close();
        cookie_hosts_.erase(host_it);
      }
      std::wstring folder = L"sources\\" + Utf8ToWide(key);
      env_cache_.erase(folder);
      std::filesystem::path data_dir =
          std::filesystem::path(GetInkBoxLocalAppDataDir()) / L"WebView2" / folder;
      std::error_code ec;
      std::filesystem::remove_all(data_dir, ec);
      result->Success();
      return;
    }

    result->NotImplemented();
#endif
  }

  void HandleScriptCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
#ifndef INKBOX_HAS_WEBVIEW2
    result->Error("unsupported", "Microsoft Edge WebView2 SDK not built into runner");
#else
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    auto getStr = [&](const char* k) -> std::string {
      if (!args) return "";
      auto it = args->find(flutter::EncodableValue(k));
      if (it == args->end()) return "";
      if (const auto* s = std::get_if<std::string>(&it->second)) return *s;
      return "";
    };
    auto getBool = [&](const char* k) -> bool {
      if (!args) return false;
      auto it = args->find(flutter::EncodableValue(k));
      if (it == args->end()) return false;
      if (const auto* b = std::get_if<bool>(&it->second)) return *b;
      return false;
    };
    const std::string id = getStr("id");
    if (id.empty()) {
      result->Error("invalid", "Missing run ID");
      return;
    }
    if (call.method_name() == "cancel") {
      auto it = headless_views_.find(id);
      if (it != headless_views_.end()) {
        if (it->second && it->second->controller) it->second->controller->Close();
        headless_views_.erase(it);
      }
      result->Success();
      return;
    }
    if (headless_views_.size() >= 5) {
      result->Error("unsupported", "Script runtime capacity exceeded");
      return;
    }
    if (call.method_name() == "run") {
      std::string script = getStr("script");
      bool has_bridge = getBool("hasBridge");
      std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> shared_res(std::move(result));
      EnsureEnvironment(L"blank", [this, id, script, has_bridge, shared_res](
                                      HRESULT hr, ICoreWebView2Environment* env) {
        if (FAILED(hr) || !env) {
          shared_res->Error("unsupported", "WebView2 environment unavailable");
          return;
        }
        env->CreateCoreWebView2Controller(
            hwnd_,
            Microsoft::WRL::Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                [this, id, script, has_bridge, shared_res, env](
                    HRESULT chr, ICoreWebView2Controller* controller) -> HRESULT {
                  if (FAILED(chr) || !controller) {
                    shared_res->Error("unsupported", "WebView2 controller unavailable");
                    return S_OK;
                  }
                  controller->put_IsVisible(FALSE);
                  auto inst = std::make_unique<WebView2Instance>();
                  inst->controller = controller;
                  controller->get_CoreWebView2(&inst->webview);
                  auto* wv = inst->webview.get();
                  headless_views_[id] = std::move(inst);

                  // Bridge window.__InkBoxHost inside CSP-isolated document via WebMessage + sync XHR.
                  wv->AddWebResourceRequestedFilter(
                      L"https://__inkbox_sync.invalid/*",
                      COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL);
                  EventRegistrationToken req_tok{};
                  wv->add_WebResourceRequested(
                      Microsoft::WRL::Callback<ICoreWebView2WebResourceRequestedEventHandler>(
                          [this, id, has_bridge, env](
                              ICoreWebView2*, ICoreWebView2WebResourceRequestedEventArgs* req_args) -> HRESULT {
                            if (!has_bridge) return S_OK;
                            wil::com_ptr<ICoreWebView2WebResourceRequest> req;
                            req_args->get_Request(&req);
                            wil::com_ptr<IStream> body_stream;
                            if (req) req->get_Content(&body_stream);
                            std::string body_str;
                            if (body_stream) {
                              char buf[4096];
                              ULONG read = 0;
                              while (SUCCEEDED(body_stream->Read(buf, sizeof(buf), &read)) && read > 0) {
                                body_str.append(buf, read);
                              }
                            }
                            wil::com_ptr<ICoreWebView2Deferral> deferral;
                            req_args->GetDeferral(&deferral);
                            flutter::EncodableMap ev;
                            ev[flutter::EncodableValue("id")] = flutter::EncodableValue(id);
                            ev[flutter::EncodableValue("payload")] = flutter::EncodableValue(body_str);
                            class SyncBridgeResult : public flutter::MethodResult<flutter::EncodableValue> {
                             public:
                              SyncBridgeResult(
                                  wil::com_ptr<ICoreWebView2Environment> env,
                                  wil::com_ptr<ICoreWebView2WebResourceRequestedEventArgs> req_args,
                                  wil::com_ptr<ICoreWebView2Deferral> deferral)
                                  : env_(std::move(env)),
                                    req_args_(std::move(req_args)),
                                    deferral_(std::move(deferral)) {}
                              void SuccessInternal(const flutter::EncodableValue* result) override {
                                std::string reply = "{\"error\":\"Bridge unavailable\"}";
                                if (result) {
                                  if (const auto* s = std::get_if<std::string>(result)) reply = *s;
                                }
                                Respond(reply);
                              }
                              void ErrorInternal(const std::string&, const std::string&,
                                                 const flutter::EncodableValue*) override {
                                Respond("{\"error\":\"Bridge error\"}");
                              }
                              void NotImplementedInternal() override {
                                Respond("{\"error\":\"Bridge not implemented\"}");
                              }
                             private:
                              void Respond(const std::string& json) {
                                auto stream = CreateUtf8Stream(json);
                                wil::com_ptr<ICoreWebView2WebResourceResponse> resp;
                                env_->CreateWebResourceResponse(
                                    stream.get(), 200, L"OK", L"Content-Type: application/json", &resp);
                                req_args_->put_Response(resp.get());
                                deferral_->Complete();
                              }
                              wil::com_ptr<ICoreWebView2Environment> env_;
                              wil::com_ptr<ICoreWebView2WebResourceRequestedEventArgs> req_args_;
                              wil::com_ptr<ICoreWebView2Deferral> deferral_;
                            };
                            script_channel_->InvokeMethod(
                                "dispatch", std::make_unique<flutter::EncodableValue>(ev),
                                std::make_unique<SyncBridgeResult>(env, req_args, deferral));
                            return S_OK;
                          })
                          .Get(),
                      &req_tok);

                  EventRegistrationToken msg_tok{};
                  wv->add_WebMessageReceived(
                      Microsoft::WRL::Callback<ICoreWebView2WebMessageReceivedEventHandler>(
                          [this, id, shared_res](
                              ICoreWebView2* sender, ICoreWebView2WebMessageReceivedEventArgs* msg_args) -> HRESULT {
                            wil::unique_cotaskmem_string msg_wide;
                            msg_args->TryGetWebMessageAsString(&msg_wide);
                            std::string msg = msg_wide ? WideToUtf8(msg_wide.get()) : "";
                            if (msg.find("\"type\":\"done\"") != std::string::npos) {
                              auto it = headless_views_.find(id);
                              if (it != headless_views_.end()) {
                                if (it->second->controller) it->second->controller->Close();
                                headless_views_.erase(it);
                              }
                              shared_res->Success(flutter::EncodableValue(msg));
                              return S_OK;
                            }
                            flutter::EncodableMap ev;
                            ev[flutter::EncodableValue("id")] = flutter::EncodableValue(id);
                            ev[flutter::EncodableValue("payload")] = flutter::EncodableValue(msg);
                            // Extract "seq" from message for async reply callback.
                            int seq = 0;
                            auto seq_pos = msg.find("\"seq\":");
                            if (seq_pos != std::string::npos) {
                              seq = atoi(msg.c_str() + seq_pos + 6);
                            }
                            class AsyncBridgeResult : public flutter::MethodResult<flutter::EncodableValue> {
                             public:
                              AsyncBridgeResult(std::string id, int seq, SourceWebViewWinHost::Impl* owner)
                                  : id_(std::move(id)), seq_(seq), owner_(owner) {}
                              void SuccessInternal(const flutter::EncodableValue* res) override {
                                std::string val = "{\"error\":\"Bridge unavailable\"}";
                                if (res) {
                                  if (const auto* s = std::get_if<std::string>(res)) val = *s;
                                }
                                Reply(val);
                              }
                              void ErrorInternal(const std::string&, const std::string&,
                                                 const flutter::EncodableValue*) override {
                                Reply("{\"error\":\"Bridge unavailable\"}");
                              }
                              void NotImplementedInternal() override {
                                Reply("{\"error\":\"Bridge unavailable\"}");
                              }
                             private:
                              void Reply(const std::string& val) {
                                auto it = owner_->headless_views_.find(id_);
                                if (it == owner_->headless_views_.end() || !it->second->webview) return;
                                std::string js = "window.__inkReply(" + std::to_string(seq_) + ", " +
                                                 EscapeJsonString(val) + ");";
                                it->second->webview->ExecuteScript(Utf8ToWide(js).c_str(), nullptr);
                              }
                              std::string id_;
                              int seq_;
                              SourceWebViewWinHost::Impl* owner_;
                            };
                            script_channel_->InvokeMethod(
                                "dispatch", std::make_unique<flutter::EncodableValue>(ev),
                                std::make_unique<AsyncBridgeResult>(id, seq, this));
                            return S_OK;
                          })
                          .Get(),
                      &msg_tok);

                  EventRegistrationToken nav_tok{};
                  wv->add_NavigationCompleted(
                      Microsoft::WRL::Callback<ICoreWebView2NavigationCompletedEventHandler>(
                          [script](ICoreWebView2* sender, ICoreWebView2NavigationCompletedEventArgs*) -> HRESULT {
                            std::string host_shim = R"JS(
                              window.__InkBoxHost = {
                                send: function(m) { window.chrome.webview.postMessage(String(m)); },
                                call: function(m) {
                                  var x = new XMLHttpRequest();
                                  x.open('POST', 'https://__inkbox_sync.invalid/call', false);
                                  x.setRequestHeader('Content-Type', 'application/json');
                                  x.send(String(m));
                                  return x.responseText || '{"error":"Source HTTP bridge unavailable"}';
                                }
                              };
                            )JS";
                            sender->ExecuteScript(Utf8ToWide(host_shim + "\n" + script).c_str(), nullptr);
                            return S_OK;
                          })
                          .Get(),
                      &nav_tok);
                  wv->NavigateToString(
                      L"<!doctype html><html><head><meta charset=\"UTF-8\">"
                      L"<meta http-equiv=\"Content-Security-Policy\" "
                      L"content=\"default-src 'none'; connect-src https://__inkbox_sync.invalid; "
                      L"script-src 'unsafe-inline' 'unsafe-eval'; style-src 'unsafe-inline';\">"
                      L"</head><body data-inkbox-source></body></html>");
                  return S_OK;
                })
                .Get());
      });
      return;
    }

    if (call.method_name() == "headlessWebView") {
      std::string source_key = getStr("sourceKey");
      std::wstring folder = IsValidHexKey(source_key) ? (L"sources\\" + Utf8ToWide(source_key))
                                                      : L"blank";
      std::string target_url = getStr("url");
      std::string raw_html = getStr("html");
      std::string js = getStr("js");
      std::string ua = getStr("userAgent");
      std::vector<std::string> seed_cookies;
      if (args) {
        auto cit = args->find(flutter::EncodableValue("seedCookies"));
        if (cit != args->end()) {
          if (const auto* list = std::get_if<flutter::EncodableList>(&cit->second)) {
            for (const auto& elem : *list) {
              if (const auto* cs = std::get_if<std::string>(&elem)) seed_cookies.push_back(*cs);
            }
          }
        }
      }
      std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> shared_res(std::move(result));
      EnsureEnvironment(folder, [this, id, target_url, raw_html, js, ua, seed_cookies, shared_res](
                                    HRESULT hr, ICoreWebView2Environment* env) {
        if (FAILED(hr) || !env) {
          shared_res->Error("unsupported", "WebView2 environment unavailable");
          return;
        }
        env->CreateCoreWebView2Controller(
            hwnd_,
            Microsoft::WRL::Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                [this, id, target_url, raw_html, js, ua, seed_cookies, shared_res](
                    HRESULT chr, ICoreWebView2Controller* controller) -> HRESULT {
                  if (FAILED(chr) || !controller) {
                    shared_res->Error("unsupported", "WebView2 controller unavailable");
                    return S_OK;
                  }
                  controller->put_IsVisible(FALSE);
                  auto inst = std::make_unique<WebView2Instance>();
                  inst->controller = controller;
                  controller->get_CoreWebView2(&inst->webview);
                  auto* wv = inst->webview.get();
                  headless_views_[id] = std::move(inst);
                  if (!ua.empty()) {
                    wil::com_ptr<ICoreWebView2Settings> settings;
                    if (SUCCEEDED(wv->get_Settings(&settings)) && settings) {
                      wil::com_ptr<ICoreWebView2Settings2> s2;
                      if (SUCCEEDED(settings->QueryInterface(IID_PPV_ARGS(&s2))) && s2) {
                        s2->put_UserAgent(Utf8ToWide(ua).c_str());
                      }
                    }
                  }

                  EventRegistrationToken nav_token{};
                  wv->add_NavigationCompleted(
                      Microsoft::WRL::Callback<ICoreWebView2NavigationCompletedEventHandler>(
                          [this, id, target_url, js, shared_res](
                              ICoreWebView2* sender, ICoreWebView2NavigationCompletedEventArgs*) -> HRESULT {
                            std::string eval_js =
                                js.empty() ? "document.documentElement.outerHTML" : js;
                            sender->ExecuteScript(
                                Utf8ToWide(eval_js).c_str(),
                                Microsoft::WRL::Callback<ICoreWebView2ExecuteScriptCompletedHandler>(
                                    [this, id, sender, target_url, shared_res](
                                        HRESULT ehr, LPCWSTR script_out) -> HRESULT {
                                      std::string body = SUCCEEDED(ehr) && script_out
                                                             ? UnquoteJsStringResult(script_out)
                                                             : "";
                                      ExtractCookies(
                                          sender, target_url,
                                          [this, id, body, target_url, shared_res](
                                              const std::string& cookies) {
                                            std::ostringstream payload;
                                            payload << "{\"body\":" << EscapeJsonString(body)
                                                    << ",\"finalUrl\":" << EscapeJsonString(target_url)
                                                    << ",\"cookies\":" << EscapeJsonString(cookies)
                                                    << "}";
                                            auto it = headless_views_.find(id);
                                            if (it != headless_views_.end()) {
                                              if (it->second->controller) it->second->controller->Close();
                                              headless_views_.erase(it);
                                            }
                                            shared_res->Success(flutter::EncodableValue(payload.str()));
                                          });
                                      return S_OK;
                                    })
                                    .Get());
                            return S_OK;
                          })
                          .Get(),
                      &nav_token);
                  ApplyCookies(wv, target_url, seed_cookies, [wv, raw_html, target_url]() {
                    if (!raw_html.empty() && target_url.empty()) {
                      wv->NavigateToString(Utf8ToWide(raw_html).c_str());
                    } else {
                      wv->Navigate(Utf8ToWide(target_url).c_str());
                    }
                  });
                  return S_OK;
                })
                .Get());
      });
      return;
    }
    result->NotImplemented();
#endif
  }

#ifdef INKBOX_HAS_WEBVIEW2
  void WireFloatingEvents(int view_id, ICoreWebView2* webview) {
    if (!webview) return;
    EventRegistrationToken nav_start_tok{};
    webview->add_NavigationStarting(
        Microsoft::WRL::Callback<ICoreWebView2NavigationStartingEventHandler>(
            [this, view_id](ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* args) -> HRESULT {
              wil::unique_cotaskmem_string uri;
              args->get_Uri(&uri);
              flutter::EncodableMap ev;
              ev[flutter::EncodableValue("viewId")] = flutter::EncodableValue(view_id);
              ev[flutter::EncodableValue("url")] = flutter::EncodableValue(uri ? WideToUtf8(uri.get()) : "");
              site_channel_->InvokeMethod("onPageStarted", std::make_unique<flutter::EncodableValue>(ev));
              return S_OK;
            })
            .Get(),
        &nav_start_tok);

    EventRegistrationToken nav_end_tok{};
    webview->add_NavigationCompleted(
        Microsoft::WRL::Callback<ICoreWebView2NavigationCompletedEventHandler>(
            [this, view_id](ICoreWebView2* sender, ICoreWebView2NavigationCompletedEventArgs* args) -> HRESULT {
              BOOL success = FALSE;
              args->get_IsSuccess(&success);
              wil::unique_cotaskmem_string uri;
              sender->get_Source(&uri);
              flutter::EncodableMap ev;
              ev[flutter::EncodableValue("viewId")] = flutter::EncodableValue(view_id);
              ev[flutter::EncodableValue("url")] = flutter::EncodableValue(uri ? WideToUtf8(uri.get()) : "");
              ev[flutter::EncodableValue("success")] = flutter::EncodableValue(success == TRUE);
              site_channel_->InvokeMethod("onPageFinished", std::make_unique<flutter::EncodableValue>(ev));
              return S_OK;
            })
            .Get(),
        &nav_end_tok);

    EventRegistrationToken title_tok{};
    webview->add_DocumentTitleChanged(
        Microsoft::WRL::Callback<ICoreWebView2DocumentTitleChangedEventHandler>(
            [this, view_id](ICoreWebView2* sender, IUnknown*) -> HRESULT {
              wil::unique_cotaskmem_string title;
              sender->get_DocumentTitle(&title);
              flutter::EncodableMap ev;
              ev[flutter::EncodableValue("viewId")] = flutter::EncodableValue(view_id);
              ev[flutter::EncodableValue("title")] = flutter::EncodableValue(title ? WideToUtf8(title.get()) : "");
              site_channel_->InvokeMethod("onTitleChanged", std::make_unique<flutter::EncodableValue>(ev));
              return S_OK;
            })
            .Get(),
        &title_tok);
  }
#endif

  HWND hwnd_;
  flutter::BinaryMessenger* messenger_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> site_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> script_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> platform_channel_;
};

SourceWebViewWinHost::SourceWebViewWinHost(HWND hwnd, flutter::BinaryMessenger* messenger)
    : impl_(std::make_unique<Impl>(hwnd, messenger)) {}

SourceWebViewWinHost::~SourceWebViewWinHost() = default;

void SourceWebViewWinHost::OnParentMovedOrResized() {
  if (impl_) impl_->OnParentMovedOrResized();
}

void SourceWebViewWinHost::Close() {
  if (impl_) impl_->Close();
}
