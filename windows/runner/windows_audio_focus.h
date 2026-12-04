#ifndef RUNNER_WINDOWS_AUDIO_FOCUS_H_
#define RUNNER_WINDOWS_AUDIO_FOCUS_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

#include <memory>

class WindowsAudioFocus {
 public:
  WindowsAudioFocus(HWND window, flutter::BinaryMessenger* messenger);
  ~WindowsAudioFocus();

  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  class State;
  std::unique_ptr<State> state_;
};

#endif  // RUNNER_WINDOWS_AUDIO_FOCUS_H_
