# SPDX-License-Identifier: CDDL-1.0

# Match the expanded RAIDZ checksum failure from CI runs 51609852733
# and 51620939662. Only use evidence from the final ztest invocation.
/^[0-9][0-9]\/[0-9][0-9] [0-9:]+ \/usr\/sbin\/ztest / {
    expanded = ($0 ~ / -K eraidz /)
    checksum_failed = zdb_failed = unexpected_error = 0
}
/raidz_reconstruct_expanded\(zio=[^)]*\) checksum failed$/ {
    checksum_failed = 1
}
/^ztest: '\/usr\/sbin\/zdb -bccsv .*' exit code 3$/ {
    zdb_failed = 1
}
/(ERROR: (AddressSanitizer|LeakSanitizer)|runtime error:|[Aa]ssertion failed)/ {
    unexpected_error = 1
}
END {
    exit !(expanded && checksum_failed && zdb_failed && !unexpected_error)
}
