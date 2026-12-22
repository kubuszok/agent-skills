# `arch4s` plugin

Skills for architecture testing Scala 3 code with [arch4s](https://github.com/kubuszok/arch4s) **0.1.1** — an
ArchUnit-style library that reads `.tasty` files (not bytecode) via `TastyInspector`, so it works for JVM,
Scala.js and Scala Native code and keeps exact type information. Covers the rule DSL, importer wiring in forked
tests, the ready-made library rules, and what changed in 0.1.1.

Docs: <https://arch4s.readthedocs.io/en/0.1.1/> (latest: <https://arch4s.readthedocs.io/en/latest/>).

Install: `/plugin install arch4s@kubuszok` (Claude Code). See the [root README](../../README.md) for other harnesses.

## Skills

| Skill | Covers |
|---|---|
| `arch4s-getting-started` | What arch4s is, module coordinates (core/lang/importer/library), wiring `TastyImporter` into a forked test JVM, a first rule with `types.should: in(pkg"..."): not(access(...))`, `check` vs `checkEither` |
| `arch4s-new-in-0-1-1` | The 0.1.1 model and DSL additions: companion-object merging, source-accurate names/positions, `Dependency.targetMember` + `access(method"Owner.member")`, `AnnotationRef` arguments, selector rule subjects, `onlyAccess`, `exactly(pkg"...")`, structured `Violation` fields, `Freeze` pruning, `Slices.noCycles`, `ImportOptions` on all entry points |
