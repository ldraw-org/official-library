# Official LDraw.org Library

This is the official repo for the [LDraw.org Library](https://library.ldraw.org)

This repo was built using the ldraw027 package as a base and applying all incremental updates from 9615 to present.

While LDraw is a case-insensitive language, for consistency, all parts (and some other non-part) file names were normalized
to all lower case during repo creation.

Parts update 2008-01 was a complete reissue of the library that removed the need to download both ldraw027 and the 
complete update rollup.  As such, this repo was created such that 2008-01 represent a complete reset (except release 
notes in the model directory) of all files.

The LDraw.org library is licensed under either CC-BY-4 or both CC-BY-2 *and* CC-BY-4. See CAReadme.txt in the ldraw 
directory for more details

## Adding a new update

    scripts/add-ldraw-update.sh -n /path/to/lcadYYRR.zip   # dry run: show what would change
    scripts/add-ldraw-update.sh /path/to/lcadYYRR.zip      # commit "Release YYYY-RR" and tag YYYY-RR
    git push origin main YYYY-RR

It applies the same file name normalization as `scripts/build-ldraw-history.sh` (shared via `scripts/ldraw-common.sh`), refuses
updates that would delete files, create case-variant paths, or are not newer than the latest release, and leaves
the tree untouched on failure. Use `-d DATE` to override the commit date (default: newest file time in the archive).
