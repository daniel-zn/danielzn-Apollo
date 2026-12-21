/**
 * @file src/platform/windows/misc.h
 * @brief Miscellaneous declarations for Windows.
 */
#pragma once

// standard includes
#include <chrono>
#include <string_view>

// platform includes
#include <Windows.h>
#include <winnt.h>

namespace platf {
  void print_status(const std::string_view &prefix, HRESULT status);
  HDESK syncThreadDesktop();

  /**
   * @brief Puts the calling thread on the input desktop while it lives, then back on the desktop it was on.
   *
   * Windows refuses display changes (ChangeDisplaySettingsEx, SetDisplayConfig, DisplayConfigSetDeviceInfo) from a
   * thread whose desktop isn't the input desktop. syncThreadDesktop() leaves the HTTPS thread on the input desktop
   * of the moment a stream starts, Winlogon at the sign-in screen, so after signing in every display change it made
   * there failed. Open one around each display change.
   */
  class input_desktop_scope_t {
  public:
    input_desktop_scope_t();
    ~input_desktop_scope_t();
    input_desktop_scope_t(const input_desktop_scope_t &) = delete;
    input_desktop_scope_t &operator=(const input_desktop_scope_t &) = delete;

  private:
    HDESK previous {nullptr};
    HDESK input {nullptr};
  };

  int64_t qpc_counter();

  std::chrono::nanoseconds qpc_time_difference(int64_t performance_counter1, int64_t performance_counter2);

  /**
   * @brief Convert a UTF-8 string into a UTF-16 wide string.
   * @param string The UTF-8 string.
   * @return The converted UTF-16 wide string.
   */
  std::wstring from_utf8(const std::string_view &string);

  /**
   * @brief Convert a UTF-16 wide string into a UTF-8 string.
   * @param string The UTF-16 wide string.
   * @return The converted UTF-8 string.
   */
  std::string to_utf8(const std::wstring_view &string);
}  // namespace platf
