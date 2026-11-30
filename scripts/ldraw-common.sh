# ldraw-common.sh: shared helpers, sourced by build-ldraw-history.sh and add-ldraw-update.sh

# This file was generated with machine assistance is marked with CCO. See LICENSE for more details

# Normalized form of a path relative to the library root.
# This is the single source of truth: the collision pre-check, mapping.tsv
# and the renaming step all use it.
#  - every directory component is lowercased
#  - the file name is lowercased only if the file lives under p/ or parts/,
#    or is one of the named files below
norm_rel() {
  awk -F/ '{
    n=NF; top=tolower($1); f=tolower($NF)
    norm = (top=="p" || top=="parts") && n>1
    if (n==1 && (f=="mklist-c.zip" || f=="mklist.exe" || f=="parts.lst")) norm=1
    if (n==2 && top=="models" && (f=="car.dat" || f=="pyramid.dat")) norm=1
    out=""
    for (i=1;i<=n;i++) { c=$i; if (i<n || norm) c=tolower(c); out=out (i>1?"/":"") c }
    # top-level files with a fixed, mixed-case canonical spelling
    if (n==1 && f=="ldconfig.ldr") out="LDConfig.ldr"
    if (n==1 && f=="ldcfgalt.ldr") out="LDCfgalt.ldr"
    print out
  }'
}
