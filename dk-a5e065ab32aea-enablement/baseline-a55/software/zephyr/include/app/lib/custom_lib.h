/*
 * Copyright (c) 2026 Altera Corporation
 * SPDX-License-Identifier: Apache-2.0
 *
 * Sample public API for the out-of-tree custom_lib.
 */

#ifndef APP_LIB_CUSTOM_LIB_H_
#define APP_LIB_CUSTOM_LIB_H_

#ifdef __cplusplus
extern "C" {
#endif

/**
 * @brief Sample library entry point.
 *
 * @param val Input value
 * @return Computed result
 */
int custom_lib_compute(int val);

#ifdef __cplusplus
}
#endif

#endif /* APP_LIB_CUSTOM_LIB_H_ */
