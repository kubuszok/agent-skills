---
name: arch4s-getting-started
description: >-
  arch4s (com.kubuszok arch4s, ArchUnit-style architecture testing for Scala 3 reading .tasty files via
  TastyInspector) setup and a first rule: module coordinates (arch4s-core/lang/importer/library), wiring
  TastyImporter into a forked test JVM with -Darch4s.tastyClasspath, the rule DSL with compile-time validated
  pkg"..."/theType"..."/typeName"..."/method"..." literals, and check vs checkEither. Use when adding arch4s
  architecture tests to a Scala 3 project or writing a first ArchRule.
license: Apache-2.0
metadata:
  library: arch4s
  library-version: "0.1.1"
---

# arch4s: getting started

How to add arch4s to a Scala 3 project and write the first architecture rule. For the 0.1.1 additions (target
members, annotation arguments, selector subjects, `onlyAccess`, `exactly`, structured violations, Freeze pruning,
slice cycles) see the sibling skill `arch4s-new-in-0-1-1`.

**Version.** Written for arch4s 0.1.1. Check the version in the user's build (`//> using dep` or
`libraryDependencies`); if it differs, prefer the docs for that version:
`https://arch4s.readthedocs.io/en/<version>/` (latest: `https://arch4s.readthedocs.io/en/latest/`). Look up versions
on Maven Central under `com.kubuszok`, never guess them. arch4s pins Scala 3.9.0.

## What arch4s is

- An **ArchUnit-style rule engine for Scala 3**, but instead of scanning JVM bytecode it reads `.tasty` files
  with `scala.tasty.inspector.TastyInspector` — works for code compiled by any Scala 3 backend (JVM / Scala.js /
  Scala Native all emit `.tasty`); the inspector itself runs on the JVM inside a forked test.
- Modules (all `com.kubuszok`, `%%` is platform-aware on sbt 2): `arch4s-core` (the model: `ScalaTypes`,
  `ScalaType`, `Member`, `Dependency`, validated name types), `arch4s-lang` (the `ArchRule` + DSL, incl. the
  compile-time validated interpolators — Hearth-based, cross-published), `arch4s-library` (ready-made rules:
  `Architectures`, `Slices`, `PublicApi`, `Freeze`, `PlantUml`, `Metrics`, `Modules`, `GeneralCodingRules`),
  `arch4s-importer` (JVM only: `TastyImporter`, needs `scala3-compiler` at runtime).
- `core`/`lang`/`library` are cross-compiled to JVM/JS/Native; only `importer` (and tests driving it) is JVM-only.

```scala
// sbt, test scope - the importer needs the compiler at runtime
libraryDependencies ++= Seq(
  "com.kubuszok" %% "arch4s-lang" % "0.1.1" % Test,
  "com.kubuszok" %% "arch4s-library" % "0.1.1" % Test,
  "com.kubuszok" %% "arch4s-importer" % "0.1.1" % Test
)

// build.sbt - hand the forked test JVM the classpath of .tasty files
Test / fork := true
Test / javaOptions += s"-Darch4s.tastyClasspath=${(Test / fullClasspath).value.map(_.data.getAbsolutePath).mkString(java.io.File.pathSeparator)}"
```

```scala
//> using scala 3.9.0
//> using dep com.kubuszok::arch4s-lang:0.1.1
//> using dep com.kubuszok::arch4s-importer:0.1.1
```

## A first rule

```scala
import arch4s.core.*
import arch4s.importer.TastyImporter
import arch4s.lang.*
import arch4s.library.Slices

class ArchitectureTest extends munit.FunSuite:
  val imported: ScalaTypes = TastyImporter.importSystemProperty("arch4s.tastyClasspath")

  test("web does not access infra") {
    val rule = types.should:
      in(pkg"com.example.app..web"):
        not(access(types in pkg"com.example.app..infra"))
    rule.check(imported) // throws Arch4sAssertionError with a formatted report
  }

  test("no package cycles") {
    Slices.noPackageCycles().check(imported)
  }
```

One `import arch4s.lang.*` is the whole DSL: roots `types` / `noTypes` / `theType[T]` / `priority(...)`, verbs
`in`, `access`, `not`, `onlyBeAccessedBy`, `methods`/`fields`/`members`/`codeUnits`/`method(...)`, selectors
`types in ...`, and the literals `pkg"..."` / `theType"..."` / `typeName"..."` / `method"..."` (validated at
**compile time**; runtime constructors `Package("...")` etc. validate too and fail with structured
`ValidationErrors`). `rule.checkEither(model)` returns `Either[NonEmptyViolations, Unit]`; `ArchRuleSet` runs many
named rules in one pass.

## Gotchas

- The inspector must run with the **same Scala 3 version** that produced the `.tasty` files (arch4s pins 3.9.0).
- Tests must be **forked** (`Test / fork := true`) so the `-D` property reaches the test JVM.
- `ArchRule` is just a description + a `ScalaTypes => EvaluationResult` function: compose with `.and`/`.or`/`.as`,
  `.named`, `.asPriority`, `.allowEmptyShould`.
- A rule matching **zero** types fails `check` unless `.allowEmptyShould`.
