# SPDX-FileCopyrightText: 2026 AminBlg
# SPDX-License-Identifier: GPL-3.0-or-later

add_executable(kallerprobe probe.cpp)
target_link_libraries(kallerprobe PRIVATE kallercore Qt6::Core Qt6::DBus)
target_compile_definitions(kallerprobe PRIVATE
    QC_PHONEBOOK_VCF="${CMAKE_CURRENT_SOURCE_DIR}/sample.vcf")

add_executable(test_callend test_callend.cpp)
target_link_libraries(test_callend PRIVATE kallercore Qt6::Test Qt6::DBus)
add_test(NAME callend COMMAND test_callend)

add_executable(test_callrefresh test_callrefresh.cpp)
target_link_libraries(test_callrefresh PRIVATE kallercore Qt6::Test Qt6::DBus)
# A private bus, because the real one can carry a real PipeWire. install.sh runs
# the tests on machines that may not have the tool, so its absence skips the test.
find_program(DBUS_RUN_SESSION dbus-run-session)
if(DBUS_RUN_SESSION)
    add_test(NAME callrefresh COMMAND ${DBUS_RUN_SESSION} -- $<TARGET_FILE:test_callrefresh>)
else()
    message(STATUS "dbus-run-session not found, so the callrefresh test is skipped")
endif()

add_executable(test_contacts test_contacts.cpp)
target_link_libraries(test_contacts PRIVATE kallercore Qt6::Test)
add_test(NAME contacts COMMAND test_contacts)

add_executable(test_migration test_migration.cpp)
target_link_libraries(test_migration PRIVATE kallercore Qt6::Test)
add_test(NAME migration COMMAND test_migration)

add_test(NAME install_sh COMMAND sh ${CMAKE_CURRENT_SOURCE_DIR}/install_sh_test.sh ${CMAKE_SOURCE_DIR}/scripts/install.sh)

add_executable(test_tabchain test_tabchain.cpp)
target_link_libraries(test_tabchain PRIVATE kallercore Qt6::Test Qt6::Quick Qt6::QuickControls2 Qt6::Widgets KF6::I18nQml)
target_compile_definitions(test_tabchain PRIVATE
    KALLER_MAIN_QML="${CMAKE_SOURCE_DIR}/src/app/qml/main.qml")
add_test(NAME tabchain COMMAND test_tabchain)
