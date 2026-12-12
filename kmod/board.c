// SPDX-License-Identifier: GPL-2.0-or-later
#include <linux/dmi.h>

/* Some kernels omit the DMI field enum from their Rust bindings. */
const char *nct6687_board_name(void);

const char *nct6687_board_name(void)
{
	return dmi_get_system_info(DMI_BOARD_NAME);
}
