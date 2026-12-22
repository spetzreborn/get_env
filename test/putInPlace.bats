#!/usr/bin/env bats
# putInPlace(): what is on disk before and after, with a copy or a link.

setup() {
    source "${BATS_TEST_DIRNAME}/../get_env"
    cd "${BATS_TEST_TMPDIR}"
    localWorkDir="${PWD}/work"
    backup="${localWorkDir}/backup/${backupTimestamp}"
    source="${localWorkDir}/dotfiles/dotfiles-master/etc/file"
    path="${PWD}/home/file"
    mkdir -p "${source%/*}" home
    echo new >"${source}"
}

teardown() {
    rm -rf "${downloadDir}"
}

@test "copy and link create what is missing" {
    putInPlace copy "${source}" "${path}"
    putInPlace link "${source}" "${path}.link"
    [ "$(cat "${path}")" = new ]
    [ "$(readlink "${path}.link")" = "${source}" ]
    [ "${outcomes}" = "new ${path}"$'\n'"linked ${path}.link"$'\n' ]
    [ ! -e "${backup}" ]
}

@test "nothing is done when it is already in place" {
    cp "${source}" "${path}"
    ln -s "${source}" "${path}.link"
    putInPlace copy "${source}" "${path}"
    putInPlace link "${source}" "${path}.link"
    [ -z "${outcomes}" ]
    [ ! -e "${backup}" ]
}

@test "another file is backed up and replaced" {
    for kind in copy link; do
        echo local >"${path}.${kind}"
        putInPlace "${kind}" "${source}" "${path}.${kind}"
        [ "$(cat "${path}.${kind}")" = new ]
        [ "$(cat "${backup}${path}.${kind}")" = local ]
    done
    [ "${outcomes}" = "updated ${path}.copy"$'\n'"linked ${path}.link"$'\n' ]
}

@test "a replaced file keeps its mode" {
    echo local >"${path}"
    chmod 600 "${path}"
    putInPlace copy "${source}" "${path}"
    [ "$(stat -c %a "${path}")" = 600 ]
}

@test "another link is backed up and replaced, the file it points to is not changed" {
    echo local >home/real
    for kind in copy link; do
        ln -s real "${path}.${kind}"
        putInPlace "${kind}" "${source}" "${path}.${kind}"
        [ "$(cat "${path}.${kind}")" = new ]
        [ "$(readlink "${backup}${path}.${kind}")" = real ]
    done
    [ ! -L "${path}.copy" ]
    [ "$(cat home/real)" = local ]
}

@test "copy replaces every link, whatever it points to" {
    mkdir home/dir
    cp "${source}" home/same
    for target in same dir missing; do
        ln -s "${target}" "${path}.${target}"
        putInPlace copy "${source}" "${path}.${target}"
        [ ! -L "${path}.${target}" ]
        [ "$(cat "${path}.${target}")" = new ]
        [ "$(readlink "${backup}${path}.${target}")" = "${target}" ]
    done
    [ -z "$(ls -A home/dir)" ]
    [ ! -e home/missing ]
}

@test "a link into the workdir is replaced without a backup" {
    for kind in copy link; do
        ln -s "${localWorkDir}/dotfiles/dotfiles-old/etc/file" "${path}.${kind}"
        putInPlace "${kind}" "${source}" "${path}.${kind}"
        [ "$(cat "${path}.${kind}")" = new ]
    done
    [ ! -e "${backup}" ]
}

@test "files2link backs up a link that points elsewhere" {
    repository=dotfiles
    branch=master
    ln -s /old/target "${path}"
    linkFiles etc "${path%/*}" file
    [ "$(readlink "${path}")" = "${source}" ]
    [ "$(readlink "${backup}${path}")" = /old/target ]
}

@test "a directory in the way stops the run, also in a dryrun" {
    mkdir "${path}"
    for dryrun in "" -n; do
        for kind in copy link; do
            run putInPlace "${kind}" "${source}" "${path}"
            [ "${status}" -ne 0 ]
            [[ "${output}" == *"A directory is in the way: ${path}"* ]]
        done
    done
    [ -z "$(ls -A "${path}")" ]
    [ ! -e "${backup}" ]
}

@test "only a changed header is not a difference, a missing header is" {
    printf '%s\n' '# %%GET_ENV%% now' new >"${source}"
    printf '%s\n' '# %%GET_ENV%% before' new >"${path}"
    putInPlace copy "${source}" "${path}"
    [ -z "${outcomes}" ]
    echo new >"${path}"
    putInPlace copy "${source}" "${path}"
    [ "${outcomes}" = "updated ${path}"$'\n' ]
}

@test "a dryrun records the same, but changes nothing" {
    dryrun="-n"
    echo local >"${path}"
    ln -s /old "${path}.link"
    putInPlace copy "${source}" "${path}"
    putInPlace copy "${source}" "${path}.new"
    putInPlace link "${source}" "${path}.link"
    [ "${outcomes}" = "updated ${path}"$'\n'"new ${path}.new"$'\n'"linked ${path}.link"$'\n' ]
    [ "$(cat "${path}")" = local ]
    [ ! -e "${path}.new" ]
    [ "$(readlink "${path}.link")" = /old ]
    [ ! -e "${backup}" ]
}

@test "stops and keeps the file when the backup fails" {
    [ "$(id -u)" -ne 0 ] || skip "root can read the file anyway"
    # Writable but not readable: the backup fails, replacing it would not.
    for kind in copy link; do
        echo local >"${path}"
        chmod 200 "${path}"
        run putInPlace "${kind}" "${source}" "${path}"
        [ "${status}" -ne 0 ]
        [[ "${output}" == *"Could not back up ${path}, not replacing it"* ]]
        chmod 600 "${path}"
        [ "$(cat "${path}")" = local ]
        [ ! -L "${path}" ]
    done
}
