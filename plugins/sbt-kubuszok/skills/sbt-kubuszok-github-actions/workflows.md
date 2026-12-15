# Workflow templates for sbt-kubuszok 0.2.7

The release workflow follows kubuszok/sbt-kubuszok's own `.github/workflows/release.yml`; the CI workflow follows
kubuszok/kindlings and kubuszok/hearth. Not every kubuszok repo matches these templates yet; the templates are the
target. The action versions were current when this was written; Dependabot keeps them up to date.

## `.github/workflows/ci.yml`

```yaml
name: CI Build

on:
  push:
    branches: [ master ]
  pull_request:
    branches: [ master ]

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true

jobs:
  check-formatting:
    runs-on: ubuntu-latest
    name: Check formatting
    steps:
      - uses: actions/checkout@v7
        with:
          fetch-depth: 0          # .scalafmt.conf `project.git = true` needs git
      - uses: kubuszok/github-actions/setup-scala@main   # coursier + JVM + apps, Maven Central mirror first
        with:
          apps: scalafmt:3.11.5   # pin to the `version` in .scalafmt.conf (see "Pin tool versions" below)
      - run: scalafmt --check

  build:
    runs-on: ubuntu-latest
    strategy:
      fail-fast: false
      matrix:
        scala: [ '2_13', '3' ]               # must match alias suffixes: ci-<platform>-<scala>
        platform: [ 'jvm', 'js', 'native' ]
        jvm: [ 'temurin:1.17.0.15' ]         # pin; sbt 2 needs 17+
        # exclude cells the build does not define, e.g.:
        # exclude:
        #   - scala: '2_13'
        #     platform: 'native'
    name: "Scala ${{ matrix.scala == '2_13' && '2.13' || '3' }} / ${{ matrix.platform }} / ${{ matrix.jvm }}"
    steps:
      - uses: actions/checkout@v7
        with:
          fetch-depth: 0
      - uses: kubuszok/github-actions/setup-scala@main   # coursier + JVM + apps, Maven Central mirror first
        with:
          jvm: ${{ matrix.jvm }}
          apps: sbt
      # only if Scala Native code links against system libraries:
      # - if: matrix.platform == 'native'
      #   run: sudo apt-get update && sudo apt-get install -y libidn2-dev
      - name: Clean, compile, test (+ coverage on JVM)
        run: sbt ci-${{ matrix.platform }}-${{ matrix.scala }}
      # optional: the JVM ci-* alias already ran coverageAggregate
      # - if: matrix.platform == 'jvm'
      #   uses: codecov/codecov-action@v7
      #   with:
      #     token: ${{ secrets.CODECOV_TOKEN }}
```

For a JDK matrix (for example 11/17/21/25), add values to `jvm` and exclude the combinations that cannot work:
Scala 2.13.16 does not run on JDK 25, and Scala 3.8+ and sbt 2 need 17+.

## `.github/workflows/release.yml`

```yaml
name: Sonatype Release

on:
  pull_request:
    branches: [ master ]
  push:
    branches: [ master ]
    tags: [ '*' ]

jobs:
  release:
    # PR snapshots let a change be tested before merging. Bot (Dependabot, Scala Steward) and fork PRs get no
    # secrets, so only trusted authors' PRs publish. Never drop this guard while `pull_request` is a trigger.
    if: >-
      github.event_name != 'pull_request' ||
      contains(fromJSON('["OWNER", "MEMBER", "COLLABORATOR"]'), github.event.pull_request.author_association)
    runs-on: ubuntu-latest
    name: ${{ startsWith(github.ref, 'refs/tags/') && 'Publish Tag as Release' || 'Publish Snapshot' }}
    steps:
      - uses: actions/checkout@v7
        with:
          fetch-depth: 0          # required: version and release/snapshot decision come from git tags
      - name: Import GPG key for signing the release
        uses: crazy-max/ghaction-import-gpg@v7
        with:
          gpg_private_key: ${{ secrets.GPG_PRIVATE_KEY }}
          passphrase: ${{ secrets.GPG_PASSPHRASE }}
      - uses: kubuszok/github-actions/setup-scala@main   # coursier + JVM + apps, Maven Central mirror first
        with:
          jvm: 'temurin:1.17.0.15'   # 'temurin:1.11.0.28' is fine for sbt 1.x builds targeting JDK 11
          apps: sbt
      - name: Publish all projects
        run: sbt ci-release
        env:
          SONATYPE_USERNAME: ${{ secrets.SONATYPE_USERNAME }}
          SONATYPE_PASSWORD: ${{ secrets.SONATYPE_PASSWORD }}
```

PR snapshots get a version like `<tag>-<n>-g<sha>-SNAPSHOT` from the PR merge commit (see "Testing a change from a
PR snapshot" in SKILL.md). `ci-release` builds every matrix cell (JVM, JS and Native), and `ubuntu-latest` has the clang that Scala Native needs.
If ci.yml installs extra native libraries, install them here as well.

## Variants

### Setup step and Maven Central mirror (every job)

`repo1.maven.org` rate-limits GitHub runners (`HTTP 429`, sometimes asking to wait for hours). Every template job
sets up its tools with one step,
[`kubuszok/github-actions/setup-scala`](https://github.com/kubuszok/github-actions/tree/main/setup-scala), right
after `actions/checkout`. It installs coursier, a JVM (`jvm:`) and coursier apps (`apps:`, `sbt scala-cli` by
default), caches coursier/sbt/ivy downloads (`cache: false` to opt out) and makes, for the rest of the job:

- the app installs (`cs install`) try the mirror before the `central` named in the apps' descriptors;
- `cs`, scala-cli and Mill use `COURSIER_REPOSITORIES=ivy2Local|<mirror>|central`;
- the sbt launcher bootstrap use `~/.sbt/repositories` (local, mirror, `maven-central`);
- every sbt 1.x/2.x build **and meta-build** resolve through a global setting that puts the mirror in
  Maven Central's place in `externalResolvers` and `sbtResolvers` and moves repo1 to the end of the chain (so
  SNAPSHOT and Google/Sonatype-only lookups never go through repo1's 429s first);
- scala-cli skip its "newer version available" lookups, which always go to repo1.

The mirror is [Google's Cloud Storage copy of Maven Central](https://storage-download.googleapis.com/maven-central/index.html).
It syncs a few times a day, so a file it does not have yet (an artifact released minutes ago) comes from repo1.
Nothing in the repository changes: builds keep their resolvers (snapshots, Android, local) and local builds
are unaffected. Rules:

- Use `setup-scala` instead of `coursier/setup-action` + `coursier/cache-action`. Calling `coursier/setup-action`
  directly loses the mirror for its app installs: `cs install` resolves apps from their descriptors' `central` and
  ignores `COURSIER_REPOSITORIES` (`Error downloading io.get-coursier.sbt:sbt-runner:latest.stable` when repo1
  rate-limits). In a repo with a composite setup action (`./.github/actions/setup-scala`), call it there.
- A job that gets Java and sbt elsewhere (`actions/setup-java` + `sbt/setup-sbt`, e.g. the dependency-graph
  workflow) runs
  [`kubuszok/github-actions/maven-central-mirror`](https://github.com/kubuszok/github-actions/tree/main/maven-central-mirror)
  right after `actions/checkout` instead: the same configuration, without installing anything.
- Do not add `resolvers += "..." at mirror` to `build.sbt` for this: sbt orders user resolvers **after** Maven
  Central, so the mirror would only be used when repo1 lacks a file. Do not use `COURSIER_MIRRORS`,
  `coursier/setup-action`'s `mirrors:` or `sbt.override.build.repos` either: they replace repo1 instead of keeping it
  as a fallback.
- A step-level `env: COURSIER_REPOSITORIES: ...` overrides the job-wide value; drop it (the action keeps
  `ivy2Local` first, which `publishLocal`-then-test jobs need) or include the mirror.
- Documentation snippet jobs (scala-cli-md-spec runners) need nothing else: scala-cli picks the configuration up
  from the environment. Do not edit snippets or the runner.
- `sbt scripted` tests start sbt with their own global base, so they do not see the global setting.

### Pin tool versions and cache every setup step

`setup-scala` (through `coursier/setup-action`) resolves an unpinned app (`apps: scalafmt`, `apps: scala-cli`) to `latest.stable` /
`latest.release`, which fetches fresh version metadata from Maven Central in every job, cache or not. GitHub runners
share IPs, so busy repos get `HTTP 429` ("Error downloading ... latest.stable") in setup steps before any build runs.

- Pin tools whose version you know: `apps: scalafmt:<version from .scalafmt.conf>`, `apps: scala-cli:<version>`.
  The `sbt` launcher can stay unpinned (it reads `project/build.properties`), but only in cached jobs.
- Keep `setup-scala`'s cache on (the default) in **every** job, including the formatting job and small script jobs;
  put `coursier/cache-action@v9` before `sbt/setup-sbt` in the dependency-graph workflow.
- A 429 that still happens with the mirror in place is transient: re-run the failed job.

### sbt 2: run sbt in the foreground

Add after `setup-scala` (in every workflow, or once in a composite setup action):

```yaml
      - name: Make `sbt` run in the foreground (sbt 2 thin client starts a background server)
        shell: bash
        run: |
          dir="$RUNNER_TEMP/sbt-foreground"; mkdir -p "$dir"
          printf '#!/usr/bin/env bash\nexec "%s" --server "$@"\n' "$(command -v sbt)" > "$dir/sbt"
          chmod +x "$dir/sbt"; echo "$dir" >> "$GITHUB_PATH"
```

Windows runners also need an `sbt.bat` wrapper (see kubuszok/lls `.github/actions/setup-scala/action.yml`).

### Scaladoc NPE on JDK 24/25

Scala 3 Scaladoc before 3.9.0 can throw a `NullPointerException` in `SignatureBuilder` on JDK 24/25 (a C2 JIT
miscompilation). Prefer JDK 17 for the release job. If a newer JDK is required, keep the class out of the JIT in
`.jvmopts`:

```
-XX:CompileCommand=quiet
-XX:CompileCommand=exclude,dotty/tools/scaladoc/translators/SignatureBuilder.*
```

### Native libraries in published JARs

Build or download the natives in the release job before `sbt ci-release`, exactly as CI does, and in CI verify that
the packaged JAR contains them (`unzip -l`). A missing library does not fail packaging.

### More heap for the release build

`ci-release` builds Scaladoc for every module × platform × Scala cell in one sbt JVM. With a large build, the
`-Xmx` in `.jvmopts` may not be enough. Raise it on the runner only:

```yaml
      - name: Give the release build more heap
        run: sed -i 's/^-Xmx.*/-Xmx8G/' .jvmopts && git update-index --assume-unchanged .jvmopts && cat .jvmopts
```

Place it before `sbt ci-release`. `assume-unchanged` keeps the edit out of `git status`.

### Without PR snapshots

If the maintainer explicitly does not want PR snapshots, drop the `pull_request` trigger together with the `if:`
guard. Never keep the trigger without the guard.

### Publish only after CI is green

Put the release job in ci.yml with `needs: [ check-formatting, build ]` and
`if: github.event_name == 'push'` (with `tags: ['*']` added to ci.yml's `push` trigger). Or keep release.yml
separate and accept that a red commit can still produce a snapshot.

### Several sbt commands in one step

```yaml
        run: sbt "scalafmtCheckAll ; ci-release"     # one argument; `sbt a b` fails on sbt 2 with "Expected ';'"
```

### Nested sbt build

```yaml
      - name: Publish the build plugin
        working-directory: my-build
        run: sbt ci-release
        env: { SONATYPE_USERNAME: ..., SONATYPE_PASSWORD: ... }
```

### Checking the version in a workflow

Use git, not sbt (on sbt 2.0, `sbt 'print x/version'` printed an empty string):

```bash
tag=$(git describe --tags --exact-match HEAD)   # fails if HEAD is not tagged
test -z "$(git status --porcelain)"
```

## `.github/dependabot.yml`

```yaml
version: 2
updates:
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "weekly"
```
