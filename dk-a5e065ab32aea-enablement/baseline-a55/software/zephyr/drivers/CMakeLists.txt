# Copyright (c) 2026 Altera Corporation
# SPDX-License-Identifier: Apache-2.0

# Customer out-of-tree drivers. List each drivers/<name>/ explicitly (no GLOB).

add_subdirectory_ifdef(CONFIG_ALTERA_SYSID sysid)
