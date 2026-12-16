/*
 * Copyright (c) 2026 Altera Corporation
 * SPDX-License-Identifier: Apache-2.0
 *
 * Altera System ID soft IP driver (public API).
 */

#ifndef APP_DRIVERS_ALTERA_SYSID_H_
#define APP_DRIVERS_ALTERA_SYSID_H_

#include <errno.h>
#include <stdint.h>

#include <zephyr/device.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef int (*altera_sysid_api_get_id_t)(const struct device *dev, uint32_t *id);
typedef int (*altera_sysid_api_get_timestamp_t)(const struct device *dev, uint32_t *timestamp);

struct altera_sysid_driver_api {
    altera_sysid_api_get_id_t get_id;
    altera_sysid_api_get_timestamp_t get_timestamp;
};

/**
 * @brief Read the unique 32-bit System ID (always from MMIO; safe after FPGA reconfig).
 *
 * @param dev SYSID device
 * @param id  Output ID value
 * @return 0 on success, negative errno on failure
 */
static inline int altera_sysid_get_id(const struct device *dev, uint32_t *id)
{
    const struct altera_sysid_driver_api *api = (const struct altera_sysid_driver_api *)dev->api;

    if (!api || !api->get_id) {
        return -ENOSYS;
    }
    return api->get_id(dev, id);
}

/**
 * @brief Read the 32-bit design generation time (Unix epoch seconds from Platform Designer).
 *
 * @param dev       SYSID device
 * @param timestamp Output build-time value
 * @return 0 on success, negative errno on failure
 */
static inline int altera_sysid_get_timestamp(const struct device *dev, uint32_t *timestamp)
{
    const struct altera_sysid_driver_api *api = (const struct altera_sysid_driver_api *)dev->api;

    if (!api || !api->get_timestamp) {
        return -ENOSYS;
    }
    return api->get_timestamp(dev, timestamp);
}

#ifdef __cplusplus
}
#endif

#endif /* APP_DRIVERS_ALTERA_SYSID_H_ */
