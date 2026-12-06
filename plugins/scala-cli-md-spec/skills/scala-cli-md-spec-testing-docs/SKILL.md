---
name: scala-cli-md-spec-testing-docs
description: >-
  Test the Scala CLI snippets embedded in markdown documentation with scala-cli-md-spec
  (com.kubuszok::scala-cli-md-spec): create scripts/test-snippets.scala with `//> using dep
  "com.kubuszok::scala-cli-md-spec:<version>"` and `testSnippets(args.toArray)`, then run
  `scala-cli run scripts/test-snippets.scala -- "$PWD/docs"`. Covers the snippet rules (`//> using`
  required, `// expected output:` / `// expected error:` / `// expected compile error:` markers,
  `// compile-only`, multi-file `// file: name - part of example` snippets, .test.scala test scope,
  cross-compilation with `//> using scala 3.9.0 3.10.1`) and the CLI flags --test-only, --list-only,
  --compile-only, --extra. Use when adding doc-snippet testing to a Scala project's docs, when a
  documentation snippet fails the test run, or when looking for why a snippet was ignored.
license: Apache-2.0
metadata:
  library: scala-cli-md-spec
  library-version: "0.3.0"
---

# Testing markdown snippets with scala-cli-md-spec

**Version.** Written for scala-cli-md-spec 0.3.0. Check the version in `scripts/test-snippets.scala` (`//> using dep "com.kubuszok::scala-cli-md-spec:..."`); if it differs, prefer the docs for that version: `https://github.com/kubuszok/scala-cli-md-spec` (latest tag). Look up versions on Maven Central (`com.kubuszok`), never guess them.

## What it is

scala-cli-md-spec extracts every ```` ```scala ```` / ```` ```java ```` fenced block from the markdown files in a
docs directory and runs each one as a **standalone** Scala CLI snippet in its own temporary directory. Each markdown
file becomes a test suite. Markdown is parsed with flexmark-java; `//> using` directives are parsed with the official
scala3-directives-parser (the same one Scala CLI uses), so quoting in directives behaves exactly like in real sources.

## Setup

The artifact is compiled with Scala 3.9+ and targets Java 17 bytecode, so it requires only **JVM 17+** at runtime; the runner script must declare at least:

```scala
// scripts/test-snippets.scala
//> using scala 3.9.0
//> using jvm 26
//> using dep "com.kubuszok::scala-cli-md-spec:0.3.0"
import com.kubuszok.scalaclimdspec.*
@main def run(args: String*): Unit = testSnippets(args.toArray) { cfg =>
  new Runner.Default(cfg) // or a custom Runner, see the sibling skill
}
```

Run from the project root:

```bash
scala-cli run scripts/test-snippets.scala -- "$PWD/docs"                                  # run all snippets
scala-cli run scripts/test-snippets.scala -- --test-only='my-markdown.md#Section*' "$PWD/docs"  # filtered
scala-cli run scripts/test-snippets.scala -- --list-only "$PWD/docs"                       # dry-run: list found snippets
scala-cli run scripts/test-snippets.scala -- --compile-only "$PWD/docs"                    # compile only, no run
```

Without any setup file, straight from Coursier:

```bash
coursier launch com.kubuszok:scala-cli-md-spec_3:0.3.0 -M com.kubuszok.scalaclimdspec.testSnippets -- "$PWD/docs"
```

Exit code is 0 when all run snippets succeed; the summary line is `All snippets run succesfully!` (sic) or
`Results: N succeed, M ignored, ...`.

## Snippet rules (what makes a block a test)

- Only ```` ```scala ```` / ```` ```java ```` blocks are considered. A block **without any `//> using` directive**
  is treated as pseudocode and **ignored**; blocks containing `libraryDependencies` are treated as sbt examples and
  ignored too. Ignored snippets are not printed during the run - they appear in the end-of-run summary (see below).
- `// expected output:` followed by `// ...` comment lines: snippet must exit 0 and its **stdout** must contain each line.
- `// expected error:` followed by comment lines: snippet must fail at runtime and its **stderr** must contain each line.
- `// expected compile error:` followed by comment lines: snippet must fail to **compile** with an error containing each line.
- `// compile-only` comment: snippet is only compiled (`scala-cli compile`), never run - use for snippets with external
  side effects (databases, APIs) or heavy deps.
- Multi-file snippets: pieces marked `// file: someName.scala - part of Example name` are grouped by the part name
  into one directory and run together. `//> using` is not required for grouped pieces. If any file ends with
  `.test.scala` (or path contains `src/test/`, or there is a `//> using target.scope test` / `test.*` directive),
  the group is run with `scala-cli test` instead of `run` - the way to demo macros (compile scope) in tests.
- Java blocks need `// file: Foo.java - part of ...` to be placed in a `.java` file.
- Cross-compilation: `//> using scala 3.9.0 3.10.1` runs the snippet once per version; `//> using platform scala-js`
  runs per platform.
- Snippets are identified as `file.md#Section[ordinal]` (or `file.md[ordinal]` without a section); `--test-only`
  takes a glob where `*` matches anything (quote it in the shell).
- Ignored snippets are not counted towards the total and are not displayed during the run or in `--list-only`:
  `Snippet N/M` and `Progress: x%` count only snippets that will actually be executed. At the very end the tool
  prints `Snippets: X found, Y to run, Z ignored` plus the list of ignored snippets (name, location, reason), so it
  is possible to tell "recognized as a snippet but ignored" apart from "not recognized as a snippet at all".

## Gotchas

- A snippet whose `@main` method is defined in a `.sc` wrapper fails to compile ("cannot be a main method since it
  cannot be accessed statically") - show runner-setup code as a multi-file snippet (`// file: test-snippets.scala - part of ...`)
  or mark it `// compile-only`.
- Docs templates like `{{ chimney_version() }}` are NOT interpolated by the library itself - a custom Runner must do
  it (see the `scala-cli-md-spec-custom-runners` skill); otherwise the literal `{{ ... }}` ends up in the snippet.
- Snippets run with the Scala CLI version installed on PATH; pass extra flags via `extraScalaCliArgs` in a custom Runner.
