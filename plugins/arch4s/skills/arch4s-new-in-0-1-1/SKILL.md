---
name: arch4s-new-in-0-1-1
description: >-
  What changed in arch4s 0.1.1 (com.kubuszok arch4s) so agents write rules against the new model: companion objects
  merged into one entry, source-accurate names/positions, Dependency.targetMember + access(method"Owner.member"),
  AnnotationRef with constant arguments, selector rule subjects (in(selector), selector.should), onlyAccess covering
  external targets, exactly(pkg"..."), structured Violation origin/target/kind keys, Freeze pruning stale
  violations, Slices.noCycles("app.(*).."), ImportOptions on importSystemProperty/importJavaClassPath. Use when
  using arch4s >= 0.1.1 features or migrating rules written against 0.1.0.
license: Apache-2.0
metadata:
  library: arch4s
  library-version: "0.1.1"
---

# arch4s 0.1.1: what's new (know-how)

Written for arch4s **0.1.1** (issues #3-#22 fixed). Docs: `https://arch4s.readthedocs.io/en/0.1.1/`. If the user's
build has 0.1.0, these APIs do not exist — check the version first (`com.kubuszok` on Maven Central).

## Model / importer fixes (0.1.0 -> 0.1.1)

- **Companion objects are merged** into the class entry (one `ScalaType` per name): givens, `derives`, smart
  constructors and singleton enum cases of `object User` are now members/dependencies of `User` — rules no longer
  miss them. Anonymous and same-named local classes of one owner merge into one entry keeping every parent and
  dependency (previously last-one-won).
- **Names are spelled as written in the source**: top-level definitions are `app.domain.UserId`, not
  `app.domain.<file>$package.UserId`; the synthetic per-file `$package` object is not a model type. Member
  signatures/`returnType`/`parameterTypes` use the same spelling as `Dependency.target` (was `repro$package.UserId`).
- **Dependency targets are always types**: packages, `<root>`, `<special-ops>` are no longer recorded (0.1.0 case
  classes produced `FieldAccess app.domain` edges). Synthetic members (`copy`, `_2`, `copy$default$2`,
  `writeReplace`, ...) add no duplicate edges — one case-class field of a forbidden type gives `<init>` + accessor
  violations only.
- **Edge origins are correct**: lambdas (`$anonfun`), local defs and nested-class methods are attributed to the
  enclosing class-owned member, so `methods { ... }` and `method(...)` find them; a named nested class's edges belong
  to the nested class only (no double counting under the outer class).
- **Positions always name the inspected file** (import-order dependent wrong files fixed); `abstract override`
  members carry `Override` + `Abstract`; the super accessor and other compiler-generated listed members carry the
  new `MemberFlag.Synthetic`.

## New model fields

- `Dependency.targetMember: Option[String]` — the called method / accessed field on `Call`/`FieldAccess` edges.
- `annotations` on `ScalaType`/`Member` are now `List[AnnotationRef]` (`AnnotationRef(ref, arguments)`), e.g.
  `@deprecated("use b", "1.2")` -> `AnnotationRef(TypeRef("scala.deprecated"), List(None -> "use b", None -> "1.2"))`.
  Match with `a.ref.fullName`, print with `a.describe`. (Breaking vs 0.1.0 `List[TypeRef]`.)
- `Violation` has optional `origin`/`originMember`/`target`/`kind`; `Violation.key` is `origin|member|target|kind` when
  present (falls back to the description) — key tooling/Freeze on structure, not message text.

## New DSL (arch4s-lang 0.1.1)

```scala
import arch4s.lang.*

// selector as the rule's subject (ArchUnit's classes().that()...should())
(types in pkg"app..").haveNameMatching("Repository$").should:
  not(access(types in pkg"app..infra"))
types.should:
  in((types in pkg"app..").withFlag(TypeFlag.Case)):   // in(selector) segment
    not(access(types in pkg"app..infra"))
// types.haveNameMatching(...) / types.annotatedWith(...) / types.withFlag(...) work directly on the root

// exactly one package, without sub-packages
types.should:
  in(exactly(pkg"app.orders")):
    not(access(types in pkg"app..infra"))

// allow-list that also covers types OUTSIDE the imported model (ArchUnit's onlyDependOnClassesThat)
types.should:
  in(pkg"app.domain"):
    onlyAccess(types in pkg"java..", types in pkg"scala..")

// restrict a directive to one target member (Dependency.targetMember)
types.should:
  in(pkg"app.service"):
    not(access(method"app.mail.Mailer.send"))   // or a simple method"send"
```

- `onlyBeAccessedBy` violations are now reported **per accessing member** (was one per dependent type).
- `.as("...")` re-describes the failure report header too; `and`/`or` keep priority (higher wins), `allowEmpty`
  (both sides must allow) and a shared `name`.

## Library rules (arch4s-library 0.1.1)

- `Slices.noCycles("app.(*)..")` — feature slices with a `(*)` capture (ArchUnit's
  `slices().matching("app.(*)..").should().beFreeOfCycles()`); `Slices.noCyclesBy("desc")(pkg => Option[String])`
  for custom grouping. Use when a cycle between features runs through different sub-packages that
  `noPackageCycles` cannot see.
- `Slices.noPackageCycles` resolves target packages through the model (opaque/nested types no longer drop edges);
  `noTypeCycles` ignores containment edges (a type vs its nested types is not a cycle).
- `Freeze.freeze(rule, store)` now **prunes stored violations that no longer occur** (ArchUnit's FreezingArchRule
  behavior) — a fixed violation that returns fails again. For read-only CI checks:
  `Freeze.freeze(rule, store, pruneStale = false)`; `Freeze.staleViolations(rule, types, store)` lists stale keys.
  Frozen keys are the structured edge keys above, so rewording a rule does not resurrect violations.

## Importer entry points (arch4s-importer 0.1.1)

All four take `ImportOptions` (default `ImportOptions()`): `importPaths(paths, options)`,
`importClasspath(cp, options)`, `importSystemProperty(name, options)`, `importJavaClassPath(options)` — 0.1.0 only
had it on the first two. E.g. `TastyImporter.importSystemProperty("arch4s.tastyClasspath", ImportOptions.doNotIncludeJars)`.
