#!/usr/bin/env fish
# Usage: ./dist_build.fish [path-to-Custom-Gimmicks-Mod]

set -l mod_dir (realpath -- (path dirname (status filename)))
set -l dist $mod_dir/dist
if test (count $argv) -gt 1
    echo 'Usage: ./dist_build.fish [path-to-Custom-Gimmicks-Mod]' >&2
    exit 1
end
for tool in tar zip unzip
    if not command -q $tool
        echo "dist_build: $tool is not on PATH" >&2
        exit 1
    end
end

set -l cgm_dir
if test (count $argv) -eq 1
    set cgm_dir (realpath -- $argv[1])
    or exit 1
    if not test -f $cgm_dir/codes/gml_GlobalScript_cgm_chart_io.gml
        echo 'dist_build: Custom Gimmicks is missing its Chart Resources adapter' >&2
        exit 1
    end
end

for file in raw/csm_vfs_image.dll codes/gml_GlobalScript_csm_vfs_image.gml vendor/csm-vfs-image/src/vfs_image.c
    if not test -s $mod_dir/$file
        echo "dist_build: missing bundled CSM VFS image component: $file" >&2
        exit 1
    end
end

set -l scratch (mktemp -d)
or exit 1
function clean_dist_stage --on-event fish_exit --inherit-variable scratch
    rm -rf -- $scratch
end

function make_mod_zip --inherit-variable scratch --argument-names source folder archive
    if not test -f $source/codepatches.json
        echo "dist_build: no codepatches.json in $source" >&2
        return 1
    end
    set -l tree (mktemp -d -- $scratch/payload.XXXXXX)
    or return 1
    mkdir -- $tree/$folder
    or return 1
    tar -C $source -cf - \
        --exclude=.git --exclude=.github --exclude=.cursor \
        --exclude=.vscode --exclude=.idea --exclude=.editorconfig --exclude=.gitignore \
        --exclude=.DS_Store --exclude=dist --exclude=tests --exclude=node_modules \
        --exclude=__pycache__ --exclude=dist_build.fish --exclude='*.csx' \
        --exclude='./vendor/csm-vfs-image/build' . \
        | tar -C $tree/$folder -xf -
    set -l pipe_status $pipestatus
    if test $pipe_status[1] -ne 0; or test $pipe_status[2] -ne 0
        echo "dist_build: could not stage $source" >&2
        return 1
    end
    pushd $tree
    or return 1
    zip -q -r -X $scratch/$archive $folder
    set -l zip_status $status
    popd
    if test $zip_status -ne 0; or not unzip -tqq $scratch/$archive
        echo "dist_build: failed to verify $archive" >&2
        return 1
    end
end

make_mod_zip $mod_dir (path basename $mod_dir) VS-Online-Mod.zip
or exit 1
if test -n "$cgm_dir"
    make_mod_zip $cgm_dir 'Custom Gimmicks' Custom-Gimmicks-Chart-Folder.zip
    or exit 1
end

mkdir -p -- $dist
or exit 1
for archive in $scratch/*.zip
    mv -f -- $archive $dist/
    or exit 1
    echo "Built $dist/"(path basename $archive)
end
