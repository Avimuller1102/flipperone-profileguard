# Upstream contribution plan

## Status (2026-11-23)

| | |
|---|---|
| Shell test | [flipperdevices/flipperos-btrfs-tools#5](https://github.com/flipperdevices/flipperos-btrfs-tools/pull/5), **merged** into `dev` as `8cc73fe` after the maintainer ran it on a Flipper One |
| Questions on #140 | posted; answered by Yury-MonZon the same day |
| AM-11, AM-13 | fixed upstream in `8c9ffc7` (Yury-MonZon), with tests in upstream `tests/accountdb.sh` |
| AM-12 | not reachable on a device (every stock carries all eight account files); `8c9ffc7` makes the profile win on that path |
| AM-10 | fixed by rafaetri in #4, merged as `438ada7` |

### Second contribution: names in the send dump (December 2026)

On 2026-11-30 upstream rewrote how migrate-profile and check-profile read `btrfs receive --dump`
(`8812ff9`, Yury-MonZon): names with a space, a backslash or non-ASCII bytes used to be dropped
from an update. The new `DUMP_AWK` had no test.

- `upstream-proposal/tests/dump-names.sh`: 21 checks of `dump_fields` and `dump_path`, on lines
  taken from real btrfs-progs 6.6.3 output (directory shortened). Passes on `dev@8812ff9` with
  dash, bash and BusyBox sh × mawk, gawk, one-true-awk and BusyBox awk; fails on the revision
  before `8812ff9`; catches four deliberately broken decoders. shellcheck clean with `-x`.
- `upstream-proposal/tools/make-dump-names.sh`: regenerates those lines on a throwaway
  loop-mounted btrfs image (root needed; touches no existing filesystem).
- Checked beyond the test: all 118 paths the decoder recovers from that dump match the real names
  on disk byte for byte, with all four awks.
- Open question, not encoded as a failure: a name holding a newline decodes correctly, but
  migrate-profile's classification is line-based, so `C <path>` splits in two and the file is not
  carried (its first half is a path that does not exist, which merge_one skips). Verified by running
  migrate-profile:252-289 verbatim on the real dump.

### Third contribution: a refused MCU state stops boot-profile (December 2026)

`9c238c8` (2026-11-30) added `mcu_state` to `scripts/boot-profile`, meant to ignore a kernel that
refuses the new `cpustate` values. boot-profile runs under `set -eu` and the loop ended on
`[ -w "$_f" ] && echo ... > "$_f"`: when the write fails, the echo is the last command of the AND
list, so errexit exits the shell there, silently, after the filesystems are unmounted and before
`kexec -e` or the SIGQUIT to init.

- Reproduced with dash, bash and BusyBox sh, using `/dev/full` as a file that is writable but
  refuses the write; the three call sites (lines 432, 811, 942 at `8812ff9`) are in errexit context.
- Fix: `[ -w "$_f" ] || continue; echo ... 2>/dev/null || true`. Refused write, accepted write
  (the state still lands) and no MCU driver all carry on in the three shells; `sh -n` passes;
  no new shellcheck findings.
- Not affected: the systemd units of flipperone-linux-build-scripts `7f9bdda`, which only fail the
  unit; kexec.target and soft-reboot.target merely want them.
- Not run on a device.

### Fourth contribution: moved and removed directories in migrate-profile (December 2026)

`btrfs send` moves a directory with a single `rename` and lists nothing under it, and removes one
by first renaming it to an orphan name (`o<ino>-<gen>-0`) and unlinking its files there.
migrate-profile drops orphan paths and treats each named path on its own, so:

- the files a user left alone in a directory they renamed or moved never reach the updated profile,
  and the directory reappears at its old name with the new build's files;
- a directory the user deleted with `rm -rf` comes back after the update (`delete_one` only removes
  a directory that ends up empty).

The tool reports "everything merged cleanly". Reproduced end to end with the real migrate-profile
(upstream `dev@8812ff9`) on a loop-mounted btrfs: `upstream-proposal/tools/repro-moved-dirs.sh`
(6 FAIL before, 7/7 PASS after). Fix: before classification, expand each `rename` whose source
is a directory in the ancestor (old paths -> deleted) or whose destination is a directory in src
(new paths -> changed), through the same noise filter and `path_differs`. Twelve scenarios compared
before and after: the six with moved or removed directories change as intended, the six others
(file edit, file delete, file rename, rename and back, new directory, no change) are byte-identical;
a directory named `';touch PWNED;$(touch PWNED)\`touch PWNED\`` is carried and runs nothing.
No new shellcheck findings. Not run through update-profile's package replay (`--no-packages`)
or on a device.

Sections below are the plan and the texts as prepared before posting. They are kept for the
record. The issue comment as posted used fully qualified references
(`flipperdevices/flipperos-btrfs-tools#4`, `#5`) so the links resolve from the other repository.

## 1. What is addressed

[flipperone-linux-build-scripts#140](https://github.com/flipperdevices/flipperone-linux-build-scripts/issues/140),
in its update-time form: when `update-profile` moves a profile onto a new build, does the owner's
credential state survive? The code under test is `libs/flipper-accountdb.awk` in
[flipperos-btrfs-tools](https://github.com/flipperdevices/flipperos-btrfs-tools). It is merged and
used by `migrate-profile`/`update-profile`, and it has no test on `dev`.

## 2. Comparison with what exists

| | Upstream `dev` | PR #4 | PR #1 | PR #2 | This project |
|---|---|---|---|---|---|
| Tests `flipper-accountdb.awk` | no | 1 case (empty base) | no (own Python prototype) | no | 9 contract + 4 proposed scenarios, properties |
| Runs on every awk | n/a | n/a | n/a | n/a | mawk, gawk, BusyBox, one-true-awk |
| Compares revisions | n/a | n/a | n/a | n/a | yes |
| Needs hardware | n/a | no | no (btrfs VM for part) | no | no |

flipperone-testing holds on-device scripts (thermal, power) and is unrelated to this code. Nothing
here replaces it.

## 3. Smallest reviewable upstream PR (a targeted test in the repo that owns the code)

**Repository:** flipperdevices/flipperos-btrfs-tools, base `dev`.

**Change:** one new file, `tests/accountdb-merge.sh`, copied unchanged from
`upstream-proposal/tests/`. It needs only `sh` and `awk`, follows the `ck` style of
`tests/entry-names.sh`, changes no code, and has 12 checks. Each one tests behaviour that upstream
has written down:

| Check | Upstream source |
|---|---|
| owner password kept over a rebuilt or the same factory record; locked account stays locked; account the owner added is carried | `flipper-accountdb.awk:4` "user-added or changed ones ride along from src" |
| untouched root, never-set factory account, and new build's added account follow the new base | `:4` "untouched accounts follow the new base" |
| no account twice | `:3` "entries cannot duplicate"; `migrate-profile:427-428` |
| membership removals and additions, gshadow admins and members | `:5` "memberships are set-merged", `LF=3,4` for gshadow; three-way removal per `merge_members` |

It does not cover the empty-base case (PR #4's own `tests/accountdb.sh` does), and it does not
encode the unresolved AM-11, AM-12 or AM-13. It works on `dev` with or without PR #4.

**Verified here** (Ubuntu 24.04, not in upstream CI, which does not exist): every combination
passes on `dev@bb92d87` and on PR #4 `@c8a97b0`, namely dash 0.5.12, bash 5.2 and BusyBox 1.36.1
sh × mawk 1.3.4, gawk 5.2.1, one-true-awk 20231127 and BusyBox awk (24 distinct combinations).
`shellcheck -s sh` is clean. It fails (exit 1) on the synthetic defect, exits 1 with a message if
`libs/flipper-accountdb.awk` is missing, and leaves nothing in `$TMPDIR`.

**PR title:** `tests: what the account merge keeps when a profile moves onto a newer build`

**PR description:**

> Adds `tests/accountdb-merge.sh`, 12 checks of what `libs/flipper-accountdb.awk` promises in its
> header, with the three files laid out the way `migrate-profile` passes them (old `_stock`, new
> build, profile). The image runs `chpasswd` at build time, so the factory record differs between
> any two builds. Most checks are about telling that apart from a password the owner set: the
> owner's password and lock survive a rebuilt factory record, accounts added by either side are
> kept, and membership removals hold.
>
> No code changes. Independent of #4, which has its own test for the empty-base case.
>
> Ran it with dash, bash and busybox sh, each with mawk, gawk, one-true-awk and busybox awk, on
> `dev` (bb92d87) and on #4; all pass, and shellcheck is clean. Not run on a board, but nothing
> here needs one. `AWK=gawk ./tests/accountdb-merge.sh` runs it with another awk.
>
> Part of flipperdevices/flipperone-linux-build-scripts#140.

## 4. Draft comment for issue #140

Post it only after the PR above is open. Replace `<PR link>`.

> `update-profile` runs the account merge in `libs/flipper-accountdb.awk` (via `migrate-profile`)
> on every update. That is where #140's credentials meet each new build, and `dev` has no test
> for it, so I proposed one in flipperos-btrfs-tools: <PR link>. It adds 12 checks of what the
> script's header promises and passes on `dev` and on #4.
>
> While testing more cases I hit three behaviours that look like decisions rather than bugs:
>
> 1. If the owner deletes the factory `user`, the next update brings back its **shadow** record
>    with the new build's factory hash. `chpasswd` re-salts it in every build, so the record always
>    looks changed by the base (`flipper-accountdb.awk:23`). passwd/group stay deleted and
>    `check_db_pair` warns, so this is an orphan record, not a login. Should a deletion in the
>    profile win here?
> 2. With #4 applied, when the old `_stock` lacks a database file, a record the owner changed
>    loses to the new build's (`:27`). Before #4 the shifted roles happened to keep the owner's.
>    This only happens when the `_stock` lacks the file. Is that intended?
> 3. For `group`/`gshadow`, every non-list field comes from the new base when both sides have the
>    record (`mergerec`), so a group password the owner set is dropped even if the build never
>    touched that record. Is that intended?
>
> All three reproduce with synthetic data on an ordinary machine:
> https://github.com/avimuller1102/flipperone-profileguard (`profileguard test --scenario AM-11
> --scenario AM-13`; AM-12 needs #4). Nothing was run on a board.

## 5. Integration roadmap (no new framework upstream)

1. The shell test above, if maintainers want it.
2. If they decide on AM-11/AM-12/AM-13, a check for the chosen behaviour in the same file, together with
   whoever implements it.
3. If flipperos-btrfs-tools gains CI, the test runs there like `entry-names.sh`.
4. This repository stays a place for the broader exploration (properties, cross-awk, revision
   compare). Upstream does not need to adopt Python.

## 6. Questions maintainers needed to answer (1, 2 and 4 answered in `8c9ffc7`; 3 and 5 still open)

1. Should a profile's deletion (or rename) of an account survive an update when the base re-salted
   it? (AM-11)
2. With no base record, should credentials side with the profile or the new build? (AM-12)
3. Is "a never-onboarded profile follows the new factory record" (AM-03) the intended answer to
   #140 decision 4, or temporary?
4. Should non-list fields of `group`/`gshadow` that the profile changed survive? Today the new
   base's fields win whenever both have the record (`mergerec` takes them from "ours"), even when
   the new base left them unchanged. A group password the owner set in `gshadow` is dropped.
5. Is a CI workflow for flipperos-btrfs-tools welcome, or should tests stay manual?

## 7. Hardware validation

See the matrix in [TESTING.md](TESTING.md#hardware-validation-matrix-specified-not-run). It needs a
supported RK3576 board and two image builds. None of it has been run.

## 8. Later, only if 0.1 proves useful

- Scenarios for `migrate-profile --keep-identity` on a loopback btrfs in a disposable VM (the
  identity files it carries next to the account databases).
- The same revision-compare for `sync-identity` (PR #2) once it is merged, reusing its own
  `FLIPPER_TOP` test hook rather than a new harness.
- Results from someone running the hardware matrix on an RK3576 board.

