/*
 * Copyright (c) 2026 Altera Corporation
 * SPDX-License-Identifier: Apache-2.0
 *
 * Zephyr driver for the Altera System ID soft IP.
 *
 * The System ID core holds a unique 32-bit id (configuration checksum-like
 * value) and a 32-bit buildtime (system generation time as Unix epoch).
 * The FPGA may be reconfigured at runtime; this driver always reads MMIO
 * and does not cache values, so it remains valid after hotplug/reconfig
 * (with the LWH2F / fabric bridge enabled).
 *
 * Typical uses:
 * - Verify System ID before loading software built for a specific design
 * - Compare expected vs actual ID after reset to catch wrong bitstream
 *
 * Register layout matches the Platform Designer System ID core
 * (compatible "altr,sysid-1.0").
 */

#define DT_DRV_COMPAT altr_sysid_1_0

#include <errno.h>
#include <time.h>

#include <zephyr/device.h>
#include <zephyr/kernel.h>
#include <zephyr/sys/device_mmio.h>
#include <zephyr/sys/sys_io.h>
#include <zephyr/sys/util.h>

#include <app/drivers/altera_sysid.h>

/* System ID registers (offsets from mapped base) */
#define SYSID_ID_REG 0x0
#define SYSID_TIMESTAMP_REG 0x4

struct altera_sysid_config {
    DEVICE_MMIO_ROM;
};

struct altera_sysid_data {
    DEVICE_MMIO_RAM;
};

static inline bool sysid_ready(const struct device *dev)
{
    return (dev != NULL) && device_is_ready(dev);
}

static inline mm_reg_t sysid_base(const struct device *dev)
{
    return DEVICE_MMIO_GET(dev);
}

static int sysid_altera_get_id(const struct device *dev, uint32_t *id)
{
    if (!dev || !id) {
        return -EINVAL;
    }

    uintptr_t base = sysid_base(dev);

    *id = sys_read32(base + SYSID_ID_REG);

    return 0;
}

static int sysid_altera_get_timestamp(const struct device *dev, uint32_t *timestamp)
{
    if (!dev || !timestamp) {
        return -EINVAL;
    }

    uintptr_t base = sysid_base(dev);

    *timestamp = sys_read32(base + SYSID_TIMESTAMP_REG);

    return 0;
}

static const struct altera_sysid_driver_api altera_sysid_api = {
    .get_id = sysid_altera_get_id,
    .get_timestamp = sysid_altera_get_timestamp,
};

static int altera_sysid_init(const struct device *dev)
{
    DEVICE_MMIO_MAP(dev, K_MEM_CACHE_NONE);

    return 0;
}

#define ALTERA_SYSID_INIT(inst)                                                                                  \
    static struct altera_sysid_data altera_sysid_data_##inst;                                                    \
    static const struct altera_sysid_config altera_sysid_config_##inst = {                                       \
        DEVICE_MMIO_ROM_INIT(DT_DRV_INST(inst)),                                                                 \
    };                                                                                                           \
    DEVICE_DT_INST_DEFINE(inst, altera_sysid_init, NULL, &altera_sysid_data_##inst, &altera_sysid_config_##inst, \
                          POST_KERNEL, CONFIG_KERNEL_INIT_PRIORITY_DEVICE, &altera_sysid_api);

DT_INST_FOREACH_STATUS_OKAY(ALTERA_SYSID_INIT)

#ifdef CONFIG_ALTERA_SYSID_SHELL
#include <zephyr/shell/shell.h>

static const struct device *sysid_shell_dev(void)
{
#if DT_HAS_COMPAT_STATUS_OKAY(DT_DRV_COMPAT)
    return DEVICE_DT_GET_ONE(DT_DRV_COMPAT);
#else
    return NULL;
#endif
}

static int cmd_sysid_id(const struct shell *sh, size_t argc, char **argv)
{
    const struct device *dev = sysid_shell_dev();
    uint32_t id;
    int ret;

    ARG_UNUSED(argc);
    ARG_UNUSED(argv);

    if (!sysid_ready(dev)) {
        shell_error(sh, "sysid device not ready (enable node + bridge)");
        return -ENODEV;
    }

    ret = altera_sysid_get_id(dev, &id);
    if (ret < 0) {
        shell_error(sh, "read id failed (%d)", ret);
        return ret;
    }

    shell_print(sh, "%u (0x%08x)", id, id);
    return 0;
}

static int cmd_sysid_buildtime(const struct shell *sh, size_t argc, char **argv)
{
    const struct device *dev = sysid_shell_dev();
    uint32_t buildtime;
    time_t t;
    struct tm tm;
    int ret;

    ARG_UNUSED(argc);
    ARG_UNUSED(argv);

    if (!sysid_ready(dev)) {
        shell_error(sh, "sysid device not ready (enable node + bridge)");
        return -ENODEV;
    }

    ret = altera_sysid_get_timestamp(dev, &buildtime);
    if (ret < 0) {
        shell_error(sh, "read buildtime failed (%d)", ret);
        return ret;
    }

    t = (time_t)buildtime;
    if (gmtime_r(&t, &tm) == NULL) {
        shell_print(sh, "%u", buildtime);
        return 0;
    }

    /* Display as calendar UTC: year+1900, mon+1. */
    shell_print(sh, "%u (%u-%u-%u %u:%u:%u UTC)", buildtime, (unsigned int)(tm.tm_year + 1900),
                (unsigned int)(tm.tm_mon + 1), (unsigned int)tm.tm_mday, (unsigned int)tm.tm_hour,
                (unsigned int)tm.tm_min, (unsigned int)tm.tm_sec);
    return 0;
}

SHELL_STATIC_SUBCMD_SET_CREATE(sub_sysid, SHELL_CMD(id, NULL, "Print System ID (unique 32-bit value)", cmd_sysid_id),
                               SHELL_CMD(buildtime, NULL, "Print design generation time (Unix epoch + UTC)",
                                         cmd_sysid_buildtime),
                               SHELL_SUBCMD_SET_END);

SHELL_CMD_REGISTER(sysid, &sub_sysid, "Altera System ID", NULL);

#endif /* CONFIG_ALTERA_SYSID_SHELL */
