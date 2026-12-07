---
name: scala-cli-md-spec-custom-runners
description: >-
  Write a custom Runner for scala-cli-md-spec (com.kubuszok::scala-cli-md-spec) to customize how markdown
  doc snippets are tested: extend or delegate to Runner.Default, implement the `adjusted` extension on Snippet
  and List[Snippet] plus `howToRun` returning a Runner.Strategy (ExpectSuccess / ExpectErrors /
  ExpectCompileErrors / CompileOnly / Ignore), interpolate {{ ... }} template macros and inject the library
  version via --extra key=value (TestConfig.extra), read template variables from the docs config (zensical.toml
  [project.extra] or mkdocs.yml extra), add flags via extraScalaCliArgs. Use when doc snippets need version
  placeholders, default scala versions, snapshot repositories, or per-snippet ignores - e.g. scripts/test-snippets.scala
  in chimney/hearth/kindlings.
license: Apache-2.0
metadata:
  library: scala-cli-md-spec
  library-version: "0.3.0"
---

# Custom Runners for scala-cli-md-spec

**Version.** Written for scala-cli-md-spec 0.3.0. Check the version in `scripts/test-snippets.scala`; if it differs, prefer the docs for that version: `https://github.com/kubuszok/scala-cli-md-spec`. Reference implementations: `scripts/test-snippets.scala` in `kubuszok/chimney`, `kubuszok/hearth`, `kubuszok/kindlings`.

## The extension points

`testSnippets(args)(cfg => ...)` builds a `Runner` from the `TestConfig`. `Runner.Default(cfg)` implements the
standard rules; extend it and delegate, or wrap another Runner:

```scala
class MyRunner(runner: Runner)(libVersion: String) extends Runner {
  export runner.{docsDir, filter, tmpDir}   // delegate the config members

  extension (snippet: Snippet)
    def adjusted: Snippet =                 // per-snippet content rewrite, before suite assembly
      runner.adjusted(snippet.copy(content = interpolate(snippet.content)))
    def howToRun: Runner.Strategy =         // per-snippet verdict
      ignored.get(snippet.stableName).fold(runner.howToRun(snippet))(Runner.Strategy.Ignore(_))

  extension (snippets: List[Snippet])
    def adjusted: List[Snippet] = runner.adjusted(snippets)  // suite-level (default: multi-file grouping)
}
```

- `Snippet.Content` is `Single(content: String)` or `Multiple(files: ListMap[String, Content.Single])`;
  rewrite it with pattern matching. `snippet.stableName` is `file.md#Section[ordinal]`, `snippet.hint` is `file.md:line`.
- `Runner.Strategy`: `ExpectSuccess(outputs)`, `ExpectErrors(errors)`, `ExpectCompileErrors(errors)`, `CompileOnly`,
  `Ignore(cause)`. The default strategy already derives all of these from `// expected ...:` comments, `// compile-only`,
  `//> using` presence and `libraryDependencies`.
- `val extraScalaCliArgs: Vector[String]` is appended to every `scala-cli run/test/compile` invocation (default:
  the three `--suppress-*-warning` flags). `val scalaCliCommand` defaults to `"scala-cli"`.
- `TestConfig.extra: Map[String, String]` holds all `--extra key=value` command-line pairs - the recommended way to
  pass the library-under-test version into the runner (CI computes it from the build, e.g. `sbt -batch -error 'print chimney/version'`).

## Version injection / template interpolation (the common case)

Docs use macros like `{{ chimney_version() }}` or `{{ scala.2_13 }}` rendered by the docs site (mkdocs-macros or
zensical macros). The test runner must replace them in snippets before running. Read the variables from the docs
config - `zensical.toml` `[project.extra]` (parse with `org.tomlj:tomlj`, flatten nested tables to dotted keys) or
`mkdocs.yml` `extra:` (parse with `org.virtuslab::scala-yaml`) - then build regexes `\{\{\s*key\s*\}\} -> value` and
fold them over each snippet's content in `adjusted`, BEFORE delegating to `runner.adjusted`. Also map the version
macro itself, e.g. `chimney_version()` -> the `--extra chimney-version=...` value:

```scala
private val replacePatterns = (cfgExtra + (raw"chimney_version\(\)" -> chimneyVersion)).map { case (k, v) =>
  (raw"\{\{\s*" + k + raw"\s*\}\}") -> v
}
```

(The flattened keys use dots for nested maps and `[i]` for list items, e.g. `libraries.scala_js`.)

Keep the docs-config pins (`scala.*`, `libraries.*` in `zensical.toml [project.extra]`, or `extra:` in `mkdocs.yml`)
in sync with the versions the build actually uses - the snippets are compiled against them. After migrating the docs
from mkdocs to zensical, the variables live in `zensical.toml [project.extra]`; the runner reads them from there
(the TOML keys are strings, unlike YAML 1.1 where `2_13` parses as int - if the site templates use
`{{ scala.2_13 }}`, Jinja looks up the integer key 213, so expose int aliases for digit-leading keys, as the
consumers' docs/main.py does).

Other typical adjustments, all done in the suite-level `adjusted` AFTER deciding `howToRun` (so that ignored/pseudocode
snippets are not accidentally turned into runnable ones): prepend a default `//> using scala <default>` to snippets
that have no scala directive; add `//> using repository <snapshots-repo>`; prepend extra `//> using dep` lines.

## Gotchas

- Interpolate templates in the per-snippet `adjusted` (before the default multi-file grouping), but add
  default directives in the suite-level `adjusted` and only to snippets whose `howToRun` is not `Ignore` - otherwise
  pseudocode snippets would gain `//> using` and become tests.
- `howToRun` for multi-file snippets aggregates per-file strategies: any `Ignore` wins, then `ExpectCompileErrors`,
  then `ExpectErrors`, else `ExpectSuccess` (outputs aggregated). With `--compile-only` (runner's `compileOnly`),
  everything except `Ignore`/`ExpectCompileErrors` becomes `CompileOnly`.
- Custom ignores are keyed by `stableName`, e.g. `"installation.md#Setup[2]" -> "dep-only snippet"`.
- The runner script itself needs the library on its classpath (`//> using dep com.kubuszok::scala-cli-md-spec:<version>`);
  on CI, publish the library locally first (e.g. `sbt publishLocal`) and pass its version via `--extra`, resolving
  SNAPSHOTs from the local ivy repo.
