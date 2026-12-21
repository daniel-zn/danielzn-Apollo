/**
 * @file tests/unit/platform/test_input_desktop_windows.cpp
 * @brief Test platf::input_desktop_scope_t in src/platform/windows/misc.cpp.
 *
 * Needs SYSTEM in a signed-in console session (only SYSTEM opens Winlogon, and the input desktop must be Default):
 * `PsExec64 -s -i <console session> test_sunshine.exe --gtest_filter=InputDesktop*`. It only validates the current
 * display configuration and changes nothing. Over ssh (session 0) it skips.
 */
#ifdef _WIN32
  #include "../../tests_common.h"

  #include <src/platform/windows/misc.h>
  #include <string>
  #include <thread>
  #include <Windows.h>

namespace {
  std::wstring desktop_name(HDESK desktop) {
    wchar_t name[64] {};
    DWORD needed = 0;
    GetUserObjectInformationW(desktop, UOI_NAME, name, sizeof(name), &needed);
    return name;
  }

  // Windows refuses this from a thread that isn't on the input desktop (ERROR_ACCESS_DENIED), like every display change
  LONG validate_display_config() {
    return SetDisplayConfig(0, nullptr, 0, nullptr, SDC_VALIDATE | SDC_USE_DATABASE_CURRENT);
  }
}  // namespace

// A stream started at the sign-in screen leaves the HTTPS thread on Winlogon (syncThreadDesktop()); after signing in,
// the virtual display's mode changes from that thread failed until Apollo restarted.
TEST(InputDesktopTests, DisplayChangesWorkFromAThreadLeftOnTheSignInDesktop) {
  std::string skip;
  LONG outside = -1, inside = -1;
  std::wstring inside_name, after_name;

  std::thread([&]() {
    HDESK input = OpenInputDesktop(0, FALSE, DESKTOP_READOBJECTS);
    const bool signed_in = input && desktop_name(input) == L"Default";
    if (input) {
      CloseDesktop(input);
    }
    HDESK winlogon = OpenDesktopW(L"Winlogon", 0, FALSE, GENERIC_ALL);
    if (!signed_in || !winlogon || !SetThreadDesktop(winlogon)) {
      skip = "needs SYSTEM in a signed-in console session (PsExec64 -s -i <session>)";
      return;
    }

    outside = validate_display_config();
    {
      platf::input_desktop_scope_t on_input_desktop;
      inside_name = desktop_name(GetThreadDesktop(GetCurrentThreadId()));
      inside = validate_display_config();
    }
    after_name = desktop_name(GetThreadDesktop(GetCurrentThreadId()));
  }).join();

  if (!skip.empty()) {
    GTEST_SKIP() << skip;
  }
  EXPECT_EQ(outside, ERROR_ACCESS_DENIED);
  EXPECT_EQ(inside_name, L"Default");
  EXPECT_EQ(inside, ERROR_SUCCESS);
  EXPECT_EQ(after_name, L"Winlogon");
}
#endif
