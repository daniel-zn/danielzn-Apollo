# windows specific packaging
install(TARGETS sunshine RUNTIME DESTINATION "." COMPONENT application)

# Hardening: include zlib1.dll (loaded via LoadLibrary() in openssl's libcrypto.a)
install(FILES "${ZLIB}" DESTINATION "." COMPONENT application)

# ViGEmBus installer
set(VIGEMBUS_INSTALLER "${CMAKE_BINARY_DIR}/vigembus_installer.exe")
file(DOWNLOAD
        "https://github.com/nefarius/ViGEmBus/releases/download/v1.21.442.0/ViGEmBus_1.21.442_x64_x86_arm64.exe"
        ${VIGEMBUS_INSTALLER}
        SHOW_PROGRESS
        EXPECTED_HASH SHA256=155c50f1eec07bdc28d2f61a3e3c2c6c132fee7328412de224695f89143316bc
        TIMEOUT 60
)
install(FILES ${VIGEMBUS_INSTALLER}
        DESTINATION "scripts"
        RENAME "vigembus_installer.exe"
        COMPONENT gamepad)

# SudoVDA runtime binaries (gitignored in repo; fetched from pinned official releases)
set(SUDOVDA_STAGE_DIR "${CMAKE_BINARY_DIR}/sudovda")
file(MAKE_DIRECTORY "${SUDOVDA_STAGE_DIR}")

# nefconc.exe from nefarius/nefcon v1.12.0 (MIT License; DigiCert EV-signed)
set(NEFCON_VERSION "v1.12.0")
set(NEFCON_ARCHIVE "${SUDOVDA_STAGE_DIR}/nefcon_${NEFCON_VERSION}.zip")
set(NEFCON_EXE "${SUDOVDA_STAGE_DIR}/nefconc.exe")
set(NEFCON_EXPECTED_SHA256 "9dba1f1a9e2b21843c4a0ca6c6ffa9e747250dd6e42c8c14325ca069ad43ea8f")
file(DOWNLOAD
        "https://github.com/nefarius/nefcon/releases/download/${NEFCON_VERSION}/nefcon_${NEFCON_VERSION}.zip"
        "${NEFCON_ARCHIVE}"
        SHOW_PROGRESS
        EXPECTED_HASH SHA256=0a1597acaa54991918016523a598f1d820a098cef633e4a2dc2e49b1cb3df5aa
        TIMEOUT 60
)
set(_nefcon_needs_extract TRUE)
if(EXISTS "${NEFCON_EXE}")
    file(SHA256 "${NEFCON_EXE}" _nefcon_actual_sha256)
    if(_nefcon_actual_sha256 STREQUAL NEFCON_EXPECTED_SHA256)
        set(_nefcon_needs_extract FALSE)
    endif()
endif()
if(_nefcon_needs_extract)
    set(_nefcon_extract_dir "${SUDOVDA_STAGE_DIR}/_nefcon_extract")
    file(REMOVE_RECURSE "${_nefcon_extract_dir}")
    file(MAKE_DIRECTORY "${_nefcon_extract_dir}")
    execute_process(
            COMMAND "${CMAKE_COMMAND}" -E tar xf "${NEFCON_ARCHIVE}" "x64/nefconc.exe"
            WORKING_DIRECTORY "${_nefcon_extract_dir}"
            RESULT_VARIABLE _nefcon_tar_result
    )
    if(NOT _nefcon_tar_result EQUAL 0 OR NOT EXISTS "${_nefcon_extract_dir}/x64/nefconc.exe")
        message(FATAL_ERROR "Failed to extract x64/nefconc.exe from ${NEFCON_ARCHIVE} (result ${_nefcon_tar_result})")
    endif()
    file(COPY_FILE "${_nefcon_extract_dir}/x64/nefconc.exe" "${NEFCON_EXE}")
    file(REMOVE_RECURSE "${_nefcon_extract_dir}")
    file(SHA256 "${NEFCON_EXE}" _nefcon_actual_sha256)
    if(NOT _nefcon_actual_sha256 STREQUAL NEFCON_EXPECTED_SHA256)
        message(FATAL_ERROR "nefconc.exe SHA-256 mismatch: got ${_nefcon_actual_sha256}, expected ${NEFCON_EXPECTED_SHA256}")
    endif()
endif()

# SudoVDA.dll matching committed SudoVDA.inf / sudovda.cat / sudovda.cer (1.10.9.289)
# Extracted from official upstream ClassicOldSong/Apollo v0.4.6 release (no standalone SudoMaker/SudoVDA release exists).
set(SUDOVDA_SOURCE_ARCHIVE "${SUDOVDA_STAGE_DIR}/upstream-Apollo-0.4.6.exe")
set(SUDOVDA_DLL "${SUDOVDA_STAGE_DIR}/SudoVDA.dll")
set(SUDOVDA_DLL_EXPECTED_SHA256 "47ee263cb5de9382c6630a2d7f3dafec4a49419f953beec869ca5dd0c460ff63")
file(DOWNLOAD
        "https://github.com/ClassicOldSong/Apollo/releases/download/v0.4.6/Apollo-0.4.6.exe"
        "${SUDOVDA_SOURCE_ARCHIVE}"
        SHOW_PROGRESS
        EXPECTED_HASH SHA256=42b2aefaacb3474511517a56b96ee9f0517f30ac38b5dd2fda9fd5b478f5021a
        TIMEOUT 120
)
set(_sudovda_needs_extract TRUE)
if(EXISTS "${SUDOVDA_DLL}")
    file(SHA256 "${SUDOVDA_DLL}" _sudovda_actual_sha256)
    if(_sudovda_actual_sha256 STREQUAL SUDOVDA_DLL_EXPECTED_SHA256)
        set(_sudovda_needs_extract FALSE)
    endif()
endif()
if(_sudovda_needs_extract)
    find_program(SEVENZIP_EXECUTABLE
            NAMES 7z 7zz 7za
            HINTS "$ENV{ProgramFiles}/7-Zip" "$ENV{ProgramW6432}/7-Zip"
            REQUIRED
    )
    set(_sudovda_extract_dir "${SUDOVDA_STAGE_DIR}/_sudovda_extract")
    file(REMOVE_RECURSE "${_sudovda_extract_dir}")
    file(MAKE_DIRECTORY "${_sudovda_extract_dir}")
    execute_process(
            COMMAND "${SEVENZIP_EXECUTABLE}" e -y "-o${_sudovda_extract_dir}" "${SUDOVDA_SOURCE_ARCHIVE}" "drivers/sudovda/SudoVDA.dll"
            RESULT_VARIABLE _sudovda_extract_result
            OUTPUT_QUIET
    )
    if(NOT _sudovda_extract_result EQUAL 0 OR NOT EXISTS "${_sudovda_extract_dir}/SudoVDA.dll")
        message(FATAL_ERROR "Failed to extract drivers/sudovda/SudoVDA.dll from ${SUDOVDA_SOURCE_ARCHIVE} (result ${_sudovda_extract_result})")
    endif()
    file(COPY_FILE "${_sudovda_extract_dir}/SudoVDA.dll" "${SUDOVDA_DLL}")
    file(REMOVE_RECURSE "${_sudovda_extract_dir}")
    file(SHA256 "${SUDOVDA_DLL}" _sudovda_actual_sha256)
    if(NOT _sudovda_actual_sha256 STREQUAL SUDOVDA_DLL_EXPECTED_SHA256)
        message(FATAL_ERROR "SudoVDA.dll SHA-256 mismatch: got ${_sudovda_actual_sha256}, expected ${SUDOVDA_DLL_EXPECTED_SHA256}")
    endif()
endif()

# Adding tools
install(TARGETS dxgi-info RUNTIME DESTINATION "tools" COMPONENT dxgi)
install(TARGETS audio-info RUNTIME DESTINATION "tools" COMPONENT audio)

# Mandatory tools
install(TARGETS sunshinesvc RUNTIME DESTINATION "tools" COMPONENT application)

# License and third-party notices (reproducible sources: repo, node_modules, MSYS2, pinned upstream URLs)
set(LICENSES_STAGE_DIR "${CMAKE_BINARY_DIR}/licenses")
file(MAKE_DIRECTORY "${LICENSES_STAGE_DIR}")

file(DOWNLOAD
        "https://raw.githubusercontent.com/nefarius/nefcon/v1.12.0/LICENSE"
        "${LICENSES_STAGE_DIR}/nefcon-LICENSE.txt"
        EXPECTED_HASH SHA256=bde47557d88ab8cf3e31a80dba70776449f8bb19247f9b0d54f46198dd867c2a
        TIMEOUT 30
)
file(DOWNLOAD
        "https://raw.githubusercontent.com/nefarius/ViGEmBus/v1.21.442.0/LICENSE"
        "${LICENSES_STAGE_DIR}/ViGEmBus-LICENSE.txt"
        EXPECTED_HASH SHA256=3959f6ca50466675190590dfd024585744b6456ae7d39a3222e6550d62882586
        TIMEOUT 30
)
file(DOWNLOAD
        "https://raw.githubusercontent.com/SudoMaker/SudoVDA/a4b09fa2aa731a964d0cb5d139cb1e6240e4da12/README.md"
        "${LICENSES_STAGE_DIR}/SudoVDA-README.md"
        EXPECTED_HASH SHA256=4eb82511c7e07056809bbda35ca7190551b8e3e604111eeff525fda51e011ea2
        TIMEOUT 30
)
file(DOWNLOAD
        "https://raw.githubusercontent.com/microsoft/Windows-driver-samples/bc620750290b6bd463a8168ade5e54255ab9cac7/LICENSE"
        "${LICENSES_STAGE_DIR}/SudoVDA-MS-PL.txt"
        EXPECTED_HASH SHA256=07639618c7b94ab9953cc61715f6325877e1854dca611ed9b1bd54497cf5e93a
        TIMEOUT 30
)
file(DOWNLOAD
        "https://raw.githubusercontent.com/TsudaKageyu/minhook/v1.3.4/LICENSE.txt"
        "${LICENSES_STAGE_DIR}/MinHook-LICENSE.txt"
        EXPECTED_HASH SHA256=d5c2224982b0b95a16b098a561335fa93f3eaf4d0aa964b7843edb986df78dc8
        TIMEOUT 30
)
file(DOWNLOAD
        "https://raw.githubusercontent.com/davidshimjs/qrcodejs/04f46c6a0708418cb7b96fc563eacae0fbf77674/LICENSE"
        "${LICENSES_STAGE_DIR}/qrcodejs-LICENSE.txt"
        EXPECTED_HASH SHA256=aaa1f349028a59432eb00222b8ddfe4d2ccebdce04cf8348dcb8d41b7068107b
        TIMEOUT 30
)
# Codec library licenses pinned to LizardByte/build-deps master recipe c0a89a80c399dcdd25fa7357d5799c0c7988d547
# (publishes branchless dist commit a9a7f86328963837e30e21c8901faba00fe81542 via .github/workflows/ci.yml:569-588)
# FFmpeg 6400860b9d4bec5ace91ec3a5e43ad76f9660579 (--enable-gpl; matches libavutil.a/libavcodec.a)
file(DOWNLOAD
        "https://raw.githubusercontent.com/FFmpeg/FFmpeg/6400860b9d4bec5ace91ec3a5e43ad76f9660579/COPYING.GPLv2"
        "${LICENSES_STAGE_DIR}/ffmpeg-COPYING.GPLv2.txt"
        EXPECTED_HASH SHA256=8177f97513213526df2cf6184d8ff986c675afb514d4e68a404010521b880643
        TIMEOUT 30
)
file(DOWNLOAD
        "https://raw.githubusercontent.com/FFmpeg/FFmpeg/6400860b9d4bec5ace91ec3a5e43ad76f9660579/COPYING.LGPLv2.1"
        "${LICENSES_STAGE_DIR}/ffmpeg-COPYING.LGPLv2.1.txt"
        EXPECTED_HASH SHA256=b634ab5640e258563c536e658cad87080553df6f34f62269a21d554844e58bfe
        TIMEOUT 30
)
file(DOWNLOAD
        "https://raw.githubusercontent.com/FFmpeg/FFmpeg/6400860b9d4bec5ace91ec3a5e43ad76f9660579/LICENSE.md"
        "${LICENSES_STAGE_DIR}/ffmpeg-LICENSE.md"
        EXPECTED_HASH SHA256=cb48bf09a11f5fb576cddb0431c8f5ed0a60157a9ec942adffc13907cbe083f2
        TIMEOUT 30
)
# SVT-AV1 v3.0.2 (exact build-deps submodule commit efc905a7c2ed155b3654d7968173622734eeb0c0)
file(DOWNLOAD
        "https://raw.githubusercontent.com/LizardByte-infrastructure/SVT-AV1/efc905a7c2ed155b3654d7968173622734eeb0c0/LICENSE.md"
        "${LICENSES_STAGE_DIR}/SVT-AV1-LICENSE.md"
        EXPECTED_HASH SHA256=0acc2fcb27472bdc9aaf8b71f37055bbdac4f54671b7d922f241bd7fcd0dd3e6
        TIMEOUT 30
)
file(DOWNLOAD
        "https://raw.githubusercontent.com/LizardByte-infrastructure/SVT-AV1/efc905a7c2ed155b3654d7968173622734eeb0c0/PATENTS.md"
        "${LICENSES_STAGE_DIR}/SVT-AV1-PATENTS.md"
        EXPECTED_HASH SHA256=20678ab10402659106dc4c147c97b2a6e94b5c0695415e15a8f195ebc3547922
        TIMEOUT 30
)
# x264 (X264_BUILD 165, exact build-deps submodule commit b35605ace3ddf7c1a5d67a2eb553f034aef41d55)
file(DOWNLOAD
        "https://raw.githubusercontent.com/LizardByte-infrastructure/x264/b35605ace3ddf7c1a5d67a2eb553f034aef41d55/COPYING"
        "${LICENSES_STAGE_DIR}/x264-COPYING.txt"
        EXPECTED_HASH SHA256=32b1062f7da84967e7019d01ab805935caa7ab7321a7ced0e30ebe75e5df1670
        TIMEOUT 30
)
# x265 v4.1 (X265_BUILD 215, exact build-deps submodule commit 1d117bed4747758b51bd2c124d738527e30392cb)
# and x265 source/dynamicHDR10/json11 bundled inside libhdr10plus.a
file(DOWNLOAD
        "https://raw.githubusercontent.com/LizardByte-infrastructure/x265_git/1d117bed4747758b51bd2c124d738527e30392cb/COPYING"
        "${LICENSES_STAGE_DIR}/x265-COPYING.txt"
        EXPECTED_HASH SHA256=d8afb1bcc7a2cfc603683b168d6987ef0a48e59e0da3693bf55c5d33b67e2b49
        TIMEOUT 30
)
file(DOWNLOAD
        "https://raw.githubusercontent.com/LizardByte-infrastructure/x265_git/1d117bed4747758b51bd2c124d738527e30392cb/source/dynamicHDR10/json11/LICENSE.txt"
        "${LICENSES_STAGE_DIR}/json11-LICENSE.txt"
        EXPECTED_HASH SHA256=950e288a2548cb33f6a90d23958806b0803f510ab17c600d661619a73ae3a6c8
        TIMEOUT 30
)
# AMD AMF headers (exact build-deps submodule commit 16f7d73e0b45c473e903e46981ed0b91efc4c091)
file(DOWNLOAD
        "https://raw.githubusercontent.com/GPUOpen-LibrariesAndSDKs/AMF/16f7d73e0b45c473e903e46981ed0b91efc4c091/LICENSE.txt"
        "${LICENSES_STAGE_DIR}/AMF-LICENSE.txt"
        EXPECTED_HASH SHA256=eb297397aaa455b5668ab67d216b83828466152dab123fa92384c6ec16b74170
        TIMEOUT 30
)
# libidn2 v2.3.8 (statically linked via MSYS2 libcurl; MSYS2 package omits license files)
file(DOWNLOAD
        "https://gitlab.com/libidn/libidn2/-/raw/v2.3.8/COPYING"
        "${LICENSES_STAGE_DIR}/libidn2-COPYING.txt"
        EXPECTED_HASH SHA256=3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986
        TIMEOUT 30
)
file(DOWNLOAD
        "https://gitlab.com/libidn/libidn2/-/raw/v2.3.8/COPYING.LESSERv3"
        "${LICENSES_STAGE_DIR}/libidn2-COPYING.LESSERv3.txt"
        EXPECTED_HASH SHA256=e3a994d82e644b03a792a930f574002658412f62407f5fee083f2555c5f23118
        TIMEOUT 30
)
file(DOWNLOAD
        "https://gitlab.com/libidn/libidn2/-/raw/v2.3.8/COPYINGv2"
        "${LICENSES_STAGE_DIR}/libidn2-COPYINGv2.txt"
        EXPECTED_HASH SHA256=edaef632cbb643e4e7a221717a6c441a4c1a7c918e6e4d56debc3d8739b233f6
        TIMEOUT 30
)
file(DOWNLOAD
        "https://gitlab.com/libidn/libidn2/-/raw/v2.3.8/COPYING.unicode"
        "${LICENSES_STAGE_DIR}/libidn2-COPYING.unicode.txt"
        EXPECTED_HASH SHA256=01d621eef165cf4d3d3dbb737aa0699178d94c6f18cf87e9dde6db3ca7790f46
        TIMEOUT 30
)
# Extract MIT license comment headers directly from checked-out NVIDIA header submodules
function(_extract_leading_c_comment src_file dst_file)
    file(READ "${src_file}" _hdr_text LIMIT 4096)
    string(FIND "${_hdr_text}" "*/" _end_pos)
    if(_end_pos EQUAL -1)
        message(FATAL_ERROR "Could not locate end of license comment header in ${src_file}")
    endif()
    math(EXPR _end_len "${_end_pos} + 2")
    string(SUBSTRING "${_hdr_text}" 0 ${_end_len} _license_header)
    file(WRITE "${dst_file}" "${_license_header}\n")
endfunction()
_extract_leading_c_comment(
        "${CMAKE_SOURCE_DIR}/third-party/nvapi-open-source-sdk/nvapi.h"
        "${LICENSES_STAGE_DIR}/nvapi-open-source-sdk-LICENSE.txt"
)
_extract_leading_c_comment(
        "${CMAKE_SOURCE_DIR}/third-party/nv-codec-headers/include/ffnvcodec/nvEncodeAPI.h"
        "${LICENSES_STAGE_DIR}/nv-codec-headers-LICENSE.txt"
)

install(FILES
        "${CMAKE_SOURCE_DIR}/LICENSE"
        "${CMAKE_SOURCE_DIR}/NOTICE"
        "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/THIRD_PARTY_NOTICES.txt"
        DESTINATION "."
        COMPONENT application)

# Bundled / linked third-party license texts
install(FILES
        "${LICENSES_STAGE_DIR}/nefcon-LICENSE.txt"
        "${LICENSES_STAGE_DIR}/ViGEmBus-LICENSE.txt"
        "${LICENSES_STAGE_DIR}/SudoVDA-README.md"
        "${LICENSES_STAGE_DIR}/SudoVDA-MS-PL.txt"
        "${LICENSES_STAGE_DIR}/MinHook-LICENSE.txt"
        "${LICENSES_STAGE_DIR}/qrcodejs-LICENSE.txt"
        "${LICENSES_STAGE_DIR}/ffmpeg-COPYING.GPLv2.txt"
        "${LICENSES_STAGE_DIR}/ffmpeg-COPYING.LGPLv2.1.txt"
        "${LICENSES_STAGE_DIR}/ffmpeg-LICENSE.md"
        "${LICENSES_STAGE_DIR}/SVT-AV1-LICENSE.md"
        "${LICENSES_STAGE_DIR}/SVT-AV1-PATENTS.md"
        "${LICENSES_STAGE_DIR}/x264-COPYING.txt"
        "${LICENSES_STAGE_DIR}/x265-COPYING.txt"
        "${LICENSES_STAGE_DIR}/json11-LICENSE.txt"
        "${LICENSES_STAGE_DIR}/AMF-LICENSE.txt"
        "${LICENSES_STAGE_DIR}/libidn2-COPYING.txt"
        "${LICENSES_STAGE_DIR}/libidn2-COPYING.LESSERv3.txt"
        "${LICENSES_STAGE_DIR}/libidn2-COPYINGv2.txt"
        "${LICENSES_STAGE_DIR}/libidn2-COPYING.unicode.txt"
        "${LICENSES_STAGE_DIR}/nvapi-open-source-sdk-LICENSE.txt"
        "${LICENSES_STAGE_DIR}/nv-codec-headers-LICENSE.txt"
        DESTINATION "licenses"
        COMPONENT application)

# Repository submodule licenses used on Windows
install(FILES "${CMAKE_SOURCE_DIR}/third-party/moonlight-common-c/LICENSE.txt" DESTINATION "licenses" RENAME "moonlight-common-c-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/third-party/moonlight-common-c/enet/LICENSE" DESTINATION "licenses" RENAME "enet-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/third-party/Simple-Web-Server/LICENSE" DESTINATION "licenses" RENAME "Simple-Web-Server-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/third-party/libdisplaydevice/LICENSE" DESTINATION "licenses" RENAME "libdisplaydevice-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/third-party/nanors/LICENSE" DESTINATION "licenses" RENAME "nanors-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/third-party/tray/LICENSE" DESTINATION "licenses" RENAME "tray-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/third-party/ViGEmClient/LICENSE" DESTINATION "licenses" RENAME "ViGEmClient-LICENSE.txt" COMPONENT application)

# Web UI bundled npm package licenses (installed during web-ui build before CPack runs)
install(FILES "${CMAKE_SOURCE_DIR}/node_modules/@lizardbyte/shared-web/LICENSE" DESTINATION "licenses" RENAME "lizardbyte-shared-web-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/node_modules/vue/LICENSE" DESTINATION "licenses" RENAME "vue-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/node_modules/vue-i18n/LICENSE" DESTINATION "licenses" RENAME "vue-i18n-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/node_modules/@fortawesome/fontawesome-free/LICENSE.txt" DESTINATION "licenses" RENAME "fontawesome-free-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/node_modules/bootstrap/LICENSE" DESTINATION "licenses" RENAME "bootstrap-LICENSE.txt" COMPONENT application)
install(FILES "${CMAKE_SOURCE_DIR}/node_modules/@popperjs/core/LICENSE.md" DESTINATION "licenses" RENAME "popperjs-core-LICENSE.md" COMPONENT application)

# MSYS2 toolchain / linked dependency licenses derived from ZLIB path
cmake_path(GET ZLIB PARENT_PATH _zlib_bin_dir)
cmake_path(GET _zlib_bin_dir PARENT_PATH _msys_prefix)
set(_msys_licenses_dir "${_msys_prefix}/share/licenses")
install(FILES "${_msys_licenses_dir}/zlib/LICENSE" DESTINATION "licenses" RENAME "zlib-LICENSE.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/openssl/LICENSE" DESTINATION "licenses" RENAME "openssl-LICENSE.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/opus/COPYING" DESTINATION "licenses" RENAME "opus-COPYING.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/boost/LICENSE" DESTINATION "licenses" RENAME "boost-LICENSE.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/miniupnpc/LICENSE" DESTINATION "licenses" RENAME "miniupnpc-LICENSE.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/curl/LICENSE" DESTINATION "licenses" RENAME "curl-LICENSE.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/libvpl/LICENSE" DESTINATION "licenses" RENAME "libvpl-LICENSE.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/json/LICENSE.MIT" DESTINATION "licenses" RENAME "nlohmann-json-LICENSE.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/gcc/COPYING3" DESTINATION "licenses" RENAME "gcc-COPYING3.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/gcc/COPYING.RUNTIME" DESTINATION "licenses" RENAME "gcc-COPYING.RUNTIME.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/winpthreads/COPYING" DESTINATION "licenses" RENAME "winpthreads-COPYING.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/brotli/LICENSE" DESTINATION "licenses" RENAME "brotli-LICENSE.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/libpsl/COPYING" DESTINATION "licenses" RENAME "libpsl-COPYING.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/libiconv/COPYING.LIB" DESTINATION "licenses" RENAME "libiconv-COPYING.LIB.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/libunistring/LICENSE.LIB" DESTINATION "licenses" RENAME "libunistring-LICENSE.LIB.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/libssh2/LICENSE" DESTINATION "licenses" RENAME "libssh2-LICENSE.txt" COMPONENT application)
install(FILES "${_msys_licenses_dir}/zstd/LICENSE" DESTINATION "licenses" RENAME "zstd-LICENSE.txt" COMPONENT application)

# Drivers
install(DIRECTORY "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/drivers/sudovda"
        DESTINATION "drivers"
        COMPONENT sudovda)
install(FILES
        "${SUDOVDA_DLL}"
        "${NEFCON_EXE}"
        DESTINATION "drivers/sudovda"
        COMPONENT sudovda)

# Mandatory scripts
install(DIRECTORY "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/misc/service/"
        DESTINATION "scripts"
        COMPONENT assets)
install(DIRECTORY "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/misc/migration/"
        DESTINATION "scripts"
        COMPONENT assets)
install(DIRECTORY "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/misc/path/"
        DESTINATION "scripts"
        COMPONENT assets)

# Configurable options for the service
install(DIRECTORY "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/misc/autostart/"
        DESTINATION "scripts"
        COMPONENT autostart)

# scripts
install(DIRECTORY "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/misc/firewall/"
        DESTINATION "scripts"
        COMPONENT firewall)
install(DIRECTORY "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/misc/gamepad/"
        DESTINATION "scripts"
        COMPONENT gamepad)

# Sunshine assets
install(DIRECTORY "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/assets/"
        DESTINATION "${SUNSHINE_ASSETS_DIR}"
        COMPONENT assets)

# copy assets (excluding shaders) to build directory, for running without install
file(COPY "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/assets/"
        DESTINATION "${CMAKE_BINARY_DIR}/assets"
        PATTERN "shaders" EXCLUDE)
# use junction for shaders directory
cmake_path(CONVERT "${SUNSHINE_SOURCE_ASSETS_DIR}/windows/assets/shaders"
        TO_NATIVE_PATH_LIST shaders_in_build_src_native)
cmake_path(CONVERT "${CMAKE_BINARY_DIR}/assets/shaders" TO_NATIVE_PATH_LIST shaders_in_build_dest_native)
execute_process(COMMAND cmd.exe /c mklink /J "${shaders_in_build_dest_native}" "${shaders_in_build_src_native}")

set(CPACK_PACKAGE_ICON "${CMAKE_SOURCE_DIR}\\\\apollo.ico")

# The name of the directory that will be created in C:/Program files/
set(CPACK_PACKAGE_INSTALL_DIRECTORY "${CPACK_PACKAGE_NAME}")

# Setting components groups and dependencies
set(CPACK_COMPONENT_GROUP_CORE_EXPANDED true)

# sunshine binary
set(CPACK_COMPONENT_APPLICATION_DISPLAY_NAME "${CMAKE_PROJECT_NAME}")
set(CPACK_COMPONENT_APPLICATION_DESCRIPTION "${CMAKE_PROJECT_NAME} main application and required components.")
set(CPACK_COMPONENT_APPLICATION_GROUP "Core")
set(CPACK_COMPONENT_APPLICATION_REQUIRED true)
set(CPACK_COMPONENT_APPLICATION_DEPENDS assets)

# service auto-start script
set(CPACK_COMPONENT_AUTOSTART_DISPLAY_NAME "Launch on Startup")
set(CPACK_COMPONENT_AUTOSTART_DESCRIPTION "If enabled, launches Apollo automatically on system startup.")
set(CPACK_COMPONENT_AUTOSTART_GROUP "Core")

# assets
set(CPACK_COMPONENT_ASSETS_DISPLAY_NAME "Required Assets")
set(CPACK_COMPONENT_ASSETS_DESCRIPTION "Shaders, default box art, and web UI.")
set(CPACK_COMPONENT_ASSETS_GROUP "Core")
set(CPACK_COMPONENT_ASSETS_REQUIRED true)

# drivers
set(CPACK_COMPONENT_SUDOVDA_DISPLAY_NAME "SudoVDA")
set(CPACK_COMPONENT_SUDOVDA_DESCRIPTION "Driver required for Virtual Display to function.")
set(CPACK_COMPONENT_SUDOVDA_GROUP "Drivers")
set(CPACK_COMPONENT_SUDOVDA_REQUIRED true)

# audio tool
set(CPACK_COMPONENT_AUDIO_DISPLAY_NAME "audio-info")
set(CPACK_COMPONENT_AUDIO_DESCRIPTION "CLI tool providing information about sound devices.")
set(CPACK_COMPONENT_AUDIO_GROUP "Tools")

# display tool
set(CPACK_COMPONENT_DXGI_DISPLAY_NAME "dxgi-info")
set(CPACK_COMPONENT_DXGI_DESCRIPTION "CLI tool providing information about graphics cards and displays.")
set(CPACK_COMPONENT_DXGI_GROUP "Tools")

# firewall scripts
set(CPACK_COMPONENT_FIREWALL_DISPLAY_NAME "Add Firewall Exclusions")
set(CPACK_COMPONENT_FIREWALL_DESCRIPTION "Scripts to enable or disable firewall rules.")
set(CPACK_COMPONENT_FIREWALL_GROUP "Scripts")

# gamepad scripts
set(CPACK_COMPONENT_GAMEPAD_DISPLAY_NAME "Virtual Gamepad")
set(CPACK_COMPONENT_GAMEPAD_DESCRIPTION "Scripts to install and uninstall Virtual Gamepad.")
set(CPACK_COMPONENT_GAMEPAD_GROUP "Scripts")

# include specific packaging
include(${CMAKE_MODULE_PATH}/packaging/windows_nsis.cmake)
include(${CMAKE_MODULE_PATH}/packaging/windows_wix.cmake)
