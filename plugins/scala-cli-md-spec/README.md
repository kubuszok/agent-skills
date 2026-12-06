# `scala-cli-md-spec` plugin

Skills for **using** [scala-cli-md-spec](https://github.com/kubuszok/scala-cli-md-spec) **0.3.0**, the library that
turns Scala CLI snippets in markdown documentation into test suites: every ```` ```scala ```` block containing
`//> using` directives is extracted to its own directory and run with `scala-cli`, so doc examples stay compilable
and runnable.

Install: `/plugin install scala-cli-md-spec@kubuszok` (Claude Code). See the [root README](../../README.md) for other harnesses.

## Skills

| Skill | Covers |
|---|---|
| `scala-cli-md-spec-testing-docs` | Setting up `test-snippets.scala` (Scala 3.9+, JVM 26+, `com.kubuszok::scala-cli-md-spec`), running it with Scala CLI or Coursier, and the snippet rules: `//> using` requirement, `// expected output:` / `// expected error:` / `// expected compile error:` / `// compile-only`, multi-file snippets (`// file: ... - part of ...`), `.test.scala` test scope, cross-compilation, `--test-only` / `--list-only` / `--compile-only` flags |
| `scala-cli-md-spec-custom-runners` | Writing a custom `Runner` (extending/delegating to `Runner.Default`): `adjusted` / `howToRun` / suite-level `adjusted`, `Runner.Strategy`, `--extra key=value` values, interpolating `{{ ... }}` templates and injecting the library version, ignoring snippets, `extraScalaCliArgs` |
