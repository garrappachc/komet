cmake_minimum_required(VERSION 3.22)
project(komet VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
include(GNUInstallDirs)

find_package(Qt6 6.8 REQUIRED COMPONENTS Quick DBus)
find_package(KF6WindowSystem REQUIRED)
find_package(LayerShellQt REQUIRED)
find_package(Plasma REQUIRED)
find_package(KF6Screen REQUIRED)
find_package(KF6Svg REQUIRED)

qt_standard_project_setup(REQUIRES 6.8)

qt_add_executable(komet src/main.cpp)
qt_add_qml_module(komet URI Komet NO_IMPORT_SCAN QML_FILES src/Main.qml src/SettingsWindow.qml src/Trash.qml src/Previews.qml src/layout.mjs)
qt_add_resources(komet agents PREFIX / BASE data FILES data/AGENTS.md) # written to ~/.config/komet on start
target_link_libraries(komet PRIVATE Qt6::Quick Qt6::DBus KF6::WindowSystem LayerShellQt::Interface Plasma::Plasma KF6::Screen KF6::Svg)

# e2e input helper, see tests/e2e/run.sh. Not installed.
find_package(PkgConfig REQUIRED)
pkg_check_modules(LIBEI REQUIRED IMPORTED_TARGET libei-1.0)
add_executable(ei-input tests/e2e/ei-input.cpp)
target_link_libraries(ei-input PRIVATE Qt6::DBus PkgConfig::LIBEI)

# KWin grants the privileged Wayland interfaces (window list, startup feedback) by
# matching the client's executable against Exec= of an installed .desktop file.
configure_file(komet.desktop.in komet.desktop @ONLY)
install(TARGETS komet)
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/komet.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES data/komet.png DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/256x256/apps)
