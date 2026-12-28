# Use the final ztest invocation and its last zdb verification.
/^[0-9][0-9]\/[0-9][0-9] [0-9:]+ \/usr\/sbin\/ztest / {
    expanded = ($0 ~ / -K eraidz /)
    raidz = ($0 ~ / -K raidz /)
    unexpected_error = 0
    zdb_status = checksum_failed = obsolete_mismatch = leaked_space = 0
    traversal_mismatch = 0
}
/^Executing \/usr\/sbin\/zdb -bccsv / {
    zdb_status = checksum_failed = obsolete_mismatch = leaked_space = 0
    traversal_mismatch = 0
}
/raidz_reconstruct_expanded\(zio=[^)]*\) checksum failed$/ {
    checksum_failed = 1
}
/^obsolete indirect mapping count mismatch for vdev [0-9]+ -- [[:xdigit:]]+ total bytes mismatched$/ {
    obsolete_mismatch = 1
}
/^leaked space: vdev [0-9]+, offset 0x[[:xdigit:]]+, size [0-9]+$/ {
    leaked_space = 1
}
/^block traversal size [0-9]+ != alloc [0-9]+ \(leaked [0-9]+\)$/ {
    traversal_mismatch = 1
}
/^ztest: '\/usr\/sbin\/zdb -bccsv .*' exit code [0-9]+$/ {
    zdb_status = $NF
}
/(ERROR: (AddressSanitizer|LeakSanitizer)|runtime error:|[Aa]ssertion failed)/ {
    unexpected_error = 1
}
END {
    if (unexpected_error)
        exit 1

    # Both eraidz and raidz runs have hit the expanded RAIDZ checksum
    # signature. See CI runs 51620939662 and 52391705979.
    if ((expanded || raidz) && zdb_status == 3 && checksum_failed) {
        print "Known zloop failure during expanded RAIDZ checksum verification"
        exit 0
    }

    # Pending DDT-log frees in leak detection, OpenZFS #18820.
    if (raidz && zdb_status == 2 && obsolete_mismatch && leaked_space &&
        traversal_mismatch) {
        print "Known zloop indirect mapping space leak report (OpenZFS #18820)"
        exit 0
    }
    exit 1
}
