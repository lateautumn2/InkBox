#ifndef RUNNER_SOURCE_WEBVIEW_WIN_H_
#define RUNNER_SOURCE_WEBVIEW_WIN_H_

#include <flutter/binary_messenger.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

class SourceWebViewWinHost {
 public:
  SourceWebViewWinHost(HWND hwnd, flutter::BinaryMessenger* messenger);
  ~SourceWebViewWinHost();

  void OnParentMovedOrResized();
  void Close();

 private:
  class Impl;
  std::unique_ptr<Impl> impl_;
};

#endif  // RUNNER_SOURCE_WEBVIEW_WIN_H_
