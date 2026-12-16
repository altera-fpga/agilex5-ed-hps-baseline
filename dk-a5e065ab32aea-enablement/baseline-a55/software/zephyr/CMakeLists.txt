# Copyright (c) 2026 Altera Corporation
# SPDX-License-Identifier: Apache-2.0

# Zephyr module root (zephyr/module.yml). Public headers under include/.
zephyr_include_directories(include)

add_subdirectory(drivers)
add_subdirectory(lib)
