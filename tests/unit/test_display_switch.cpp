/**
 * @file tests/unit/test_display_switch.cpp
 * @brief Test src/display_switch.h: what happens to the virtual display when a client launches or resumes.
 */
#include "../tests_common.h"

#include <algorithm>
#include <array>
#include <random>
#include <vector>

#include <src/display_switch.h>

using display_switch::display_mode_t;
using display_switch::step_e;

TEST(DisplaySwitchTest, AnotherClientAlwaysGetsANewDisplay) {
  // Mac (2560x1440@60) owns the display and has left, the phone (2556x1179@120) connects alone
  EXPECT_EQ(display_switch::on_connect(false, false, false), step_e::recreate);
  // Even when the display already runs at the new client's mode
  EXPECT_EQ(display_switch::on_connect(false, false, true), step_e::recreate);
}

TEST(DisplaySwitchTest, TheSameClientKeepsOrChangesInPlace) {
  EXPECT_EQ(display_switch::on_connect(false, true, true), step_e::keep);
  EXPECT_EQ(display_switch::on_connect(false, true, false), step_e::change_in_place);
}

TEST(DisplaySwitchTest, WhileAnotherClientStreamsTheDisplayStaysAsItIs) {
  // The TV streams at 3840x2160@60, the phone joins at 2556x1179@120: the TV keeps its display
  EXPECT_EQ(display_switch::on_connect(true, false, false), step_e::keep);
  EXPECT_EQ(display_switch::on_connect(true, false, true), step_e::keep);
  // The owner reconnecting while the phone still streams doesn't change it either
  EXPECT_EQ(display_switch::on_connect(true, true, false), step_e::keep);
  EXPECT_EQ(display_switch::on_connect(true, true, true), step_e::keep);
}

TEST(DisplaySwitchTest, AnInPlaceChangeThatDidNotHoldRecreates) {
  EXPECT_EQ(display_switch::after_in_place(false), step_e::recreate);
  EXPECT_EQ(display_switch::after_in_place(true), step_e::keep);
}

TEST(DisplaySwitchTest, MatchesWithinOneHertz) {
  constexpr display_mode_t phone {2556, 1179, 120};
  EXPECT_TRUE(display_switch::matches(phone, 2556, 1179, 120000));
  EXPECT_TRUE(display_switch::matches({2556, 1179, 119}, 2556, 1179, 119880));
  EXPECT_TRUE(display_switch::matches({1920, 1080, 59}, 1920, 1080, 59940));
  EXPECT_FALSE(display_switch::matches(phone, 2556, 1179, 60000));
  EXPECT_FALSE(display_switch::matches(phone, 2560, 1179, 120000));
  EXPECT_FALSE(display_switch::matches(phone, 2556, 1440, 120000));
}

TEST(DisplaySwitchTest, AChangeHoldsOnlyIfEveryReadingShowsIt) {
  constexpr display_mode_t mac {2560, 1440, 60};
  constexpr display_mode_t phone {2556, 1179, 120};

  constexpr std::array<display_mode_t, 3> stuck {phone, phone, phone};
  EXPECT_TRUE(display_switch::held(stuck, 2556, 1179, 120000));

  // Never took
  constexpr std::array<display_mode_t, 1> ignored {mac};
  EXPECT_FALSE(display_switch::held(ignored, 2556, 1179, 120000));

  // Reported the new mode at first, then fell back to the old one
  constexpr std::array<display_mode_t, 2> fell_back {phone, mac};
  EXPECT_FALSE(display_switch::held(fell_back, 2556, 1179, 120000));

  // Nothing could be read
  EXPECT_FALSE(display_switch::held(std::span<const display_mode_t> {}, 2556, 1179, 120000));
}

/// Exhaustive & property: on_connect satisfies its full 8-state truth table and held() equals non-empty conjunction of matches().
TEST(DisplaySwitchTest, ExhaustiveOnConnectAndPropertyHeld) {
  for (bool others : {false, true}) {
    for (bool same : {false, true}) {
      for (bool match : {false, true}) {
        step_e got = display_switch::on_connect(others, same, match);
        if (others) {
          EXPECT_EQ(got, step_e::keep);
        } else if (!same) {
          EXPECT_EQ(got, step_e::recreate);
        } else {
          EXPECT_EQ(got, match ? step_e::keep : step_e::change_in_place);
        }
      }
    }
  }

  std::mt19937_64 rng(0xD1500001ULL);
  for (int trial = 0; trial < 200; ++trial) {
    uint32_t w = (rng() & 1) ? 1920u : 2560u;
    uint32_t h = (rng() & 1) ? 1080u : 1440u;
    int fps = 60000 + static_cast<int>(rng() % 60001);
    std::size_t n = rng() % 6;
    std::vector<display_mode_t> readings;
    readings.reserve(n);
    bool all_match = (n != 0);
    for (std::size_t i = 0; i < n; ++i) {
      display_mode_t m {
        (rng() % 5 == 0) ? w + 1 : w,
        (rng() % 5 == 0) ? h + 1 : h,
        (fps / 1000) + static_cast<int>(rng() % 5) - 2,
      };
      readings.push_back(m);
      all_match = all_match && display_switch::matches(m, w, h, fps);
    }
    EXPECT_EQ(display_switch::held(readings, w, h, fps), all_match);
  }
}
