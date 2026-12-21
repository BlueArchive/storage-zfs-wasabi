#!/bin/ksh -p
# SPDX-License-Identifier: CDDL-1.0
#
# CDDL HEADER START
#
# The contents of this file are subject to the terms of the
# Common Development and Distribution License (the "License").
# You may not use this file except in compliance with the License.
#
# You can obtain a copy of the license at usr/src/OPENSOLARIS.LICENSE
# or https://opensource.org/licenses/CDDL-1.0.
# See the License for the specific language governing permissions
# and limitations under the License.
#
# When distributing Covered Code, include this CDDL HEADER in each
# file and include the License file at usr/src/OPENSOLARIS.LICENSE.
# If applicable, add the following below this CDDL HEADER, with the
# fields enclosed by brackets "[]" replaced with your own identifying
# information: Portions Copyright [yyyy] [name of copyright owner]
#
# CDDL HEADER END
#

#
# Copyright 2007 Sun Microsystems, Inc.  All rights reserved.
# Use is subject to license terms.
#

#
# Copyright (c) 2013, 2016 by Delphix. All rights reserved.
#

#
# Copyright (c) 2026, Klara Systems, Inc.  All rights reserved.
#

. $STF_SUITE/tests/functional/rorw/rorw.kshlib

#
# DESCRIPTION:
# Upgrading a pool imported read-only to read-write must fail when the
# underlying pool disks are not writable.
#
# STRATEGY:
# 1. Create a pool, export, and import it read-only
# 2. Inject write IO errors on the pool vdevs
# 3. Verify readonly=off fails and the pool stays read-only
#
# Note: chmod a-w on file vdevs is not enough — ZFS keeps O_RDWR fds open
# from import, and mode bits on the path do not affect those fds.
#

verify_runnable "global"

log_unsupported "skipped until spa_stop_writeable_load can tear down sync on persistently failed devices"

function cleanup
{
	zinject -c all >/dev/null 2>&1
	rorw_cleanup
}

log_assert "readonly=off fails when pool vdevs are not writable"
log_onexit cleanup

RORW_FS_COUNT=1
rorw_setup_stripe
rorw_export_import_readonly
rorw_verify_readonly

# spa_make_writeable() must write labels/uberblocks; make those writes fail.
typeset vdev
for vdev in "${RORW_VDEVS[@]}"; do
	log_must zinject -d "$vdev" -e io -T write "$RORW_POOL"
done

log_mustnot zpool set readonly=off "$RORW_POOL"
log_must test "$(get_pool_prop readonly "$RORW_POOL")" == "on"
rorw_verify_readonly

log_must zinject -c all

log_pass "Filesystem with unwriteable disks failed upgrade from ro to rw"
