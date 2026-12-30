---
name: hearth-getting-started
description: >-
  Hearth (com.kubuszok hearth, Scala macros standard library) setup and project structure for writing Scala 2.13
  and/or Scala 3 macros - sbt, Mill and Scala CLI coordinates, the hearth-cross-quotes compiler plugin for Scala 3,
  MacroCommons / MacroCommonsScala2 / MacroCommonsScala3, shared macro trait plus thin per-version adapters (`def
  ... = macro`, `inline def ... = ${ ... }`, or generated with @MacroAdapters and MacroAdapters.forward since 0.4.8),
  hearth-munit tests, docs links and common misconceptions. Use when
  starting a new Hearth-based macro (type class derivation, DSL, DI, mocking), adding Hearth to a build, or wiring
  macro entry points.
license: Apache-2.0
metadata:
  library: hearth
  library-version: "0.4.7"
---

# Hearth: getting started

How to add Hearth to a build and structure a macro library on top of it (single-version or cross-compiled Scala 2.13 + Scala 3). For deeper topics see the sibling skills listed at the end.

**Version.** Written for Hearth 0.4.7. Check the version in the user's build (build.sbt / build.mill / project.scala `//> using dep`); if it differs, prefer the docs for that version: `https://scala-hearth.readthedocs.io/en/<version>/` (latest: https://scala-hearth.readthedocs.io/en/latest/ - NOT `hearth.readthedocs.io`, an unrelated Python project). Look up versions on Maven Central (`com.kubuszok`), never guess them.

## What Hearth is (and is not)

- A **standard library for macros**: `Type`, `Expr`, `Method`, `CaseClass`, `Enum`, `SingletonValue`, `NamedTuple`, `JavaBean`, `AnonymousInstance`, `DestructuredExpr`, `ValDefsCache`/`ValDefBuilder`, `LambdaBuilder`, `MatchCase`, implicit summoning with failure reasons, `MIO` (Macro IO) for error aggregation + logging, Standard Extensions (`IsCollection`, `IsMap`, `IsOption`, `IsEither`, `IsValueType`) discovered from the classpath.
- Its main value is **corner cases already handled** (type params reapplied to subtypes/methods, singletons, opaque types, named tuples, Java enums, default values, recursive types) - useful even for a Scala 3-only or Scala 2-only macro.
- It is **not** a translation layer that runs Scala 2 macros on Scala 3, and it does not hide the native API: `UntypedType` is `c.Type`/`TypeRepr`, `UntypedExpr` is `c.Tree`/`Term`, and every `Type`/`Expr` converts both ways. Write ~90% with Hearth, drop to native code where needed.
- Not only for derivation: DI (`enclosingScope`), mocks (`AnonymousInstance`), optics/DSLs/parsers (`DestructuredExpr`).
- You may not need a macro library at all if you only quote/splice values (Scala 3 `inline`, `scala.compiletime`, `Mirror`).

Common misconceptions to correct: "Hearth is mainly for cross-compiling" (no - single-version is first-class); "Cross Quotes add overhead" (no - rewritten once when the macro library compiles); "prototype in raw `quotes.reflect` and port later" (not recommended - you rebuild the corner-case handling).

## Dependencies

Artifacts (all `com.kubuszok`): `hearth` (core, pulls `hearth-micro-fp` and `hearth-better-printers`), `hearth-cross-quotes` (Scala 3 compiler plugin; on Scala 2.13 it is a macro library pulled in transitively), `hearth-munit` (test utilities). Built against Scala 2.13 and Scala 3 LTS (3.3), JDK 11 bytecode, JVM/Scala.js/Scala Native. On Scala Native, Hearth follows the newest Scala Native release: 0.4.8 is built against Scala Native 0.5.14, so the project's `sbt-scala-native` must be 0.5.14 or newer (upgrade the plugin rather than pinning an older Hearth); Hearth 0.4.7 was built against 0.5.13 and needs 0.5.13+ (with 0.5.12 linking fails with `Unknown field java.lang.Class`). On Scala.js Hearth is built with 1.23.0 (use sbt-scalajs 1.23.0+).

**sbt** (single platform: `%%`; cross-platform with sbt-crossproject/sbt-projectmatrix: `%%%`):

```scala
libraryDependencies += "com.kubuszok" %% "hearth" % "0.4.7"
libraryDependencies += "com.kubuszok" %% "hearth-munit" % "0.4.7" % Test

// Cross Quotes: Scala 3 only, as a compiler plugin (JVM artifact, so `%%`, never `%%%`)
libraryDependencies ++= (CrossVersion.partialVersion(scalaVersion.value) match {
  case Some((3, _)) => Seq(compilerPlugin("com.kubuszok" %% "hearth-cross-quotes" % "0.4.7"))
  case _            => Seq.empty
})

// Scala 2.13: macro bundles refer to `scala.reflect.macros`; since 0.4.7 Hearth does not bring it transitively
libraryDependencies ++= (CrossVersion.partialVersion(scalaVersion.value) match {
  case Some((2, 13)) => Seq("org.scala-lang" % "scala-reflect" % scalaVersion.value % Provided)
  case _             => Seq.empty
})

// Recommended on Scala 2.13: `import x.{A as B}`, `&` types and `*` varargs used by Hearth examples
scalacOptions ++= (CrossVersion.partialVersion(scalaVersion.value) match {
  case Some((2, 13)) => Seq("-Xsource:3")
  case _             => Seq.empty
})
```

(The plugin artifact is `hearth-cross-quotes_3`; if you write the suffix by hand use `"com.kubuszok" % "hearth-cross-quotes_3" % "0.4.7"`.)

**Mill** (1.x names; Mill 0.12 uses `ivyDeps`/`scalacPluginIvyDeps`/`ivy"..."`):

```scala
def mvnDeps = Seq(mvn"com.kubuszok::hearth:0.4.7")
def scalacPluginMvnDeps = // only in the Scala 3 cross module
  Seq(mvn"com.kubuszok::hearth-cross-quotes:0.4.7")
```

**Scala CLI**:

```scala
//> using dep com.kubuszok::hearth:0.4.7
//> using test.dep com.kubuszok::hearth-munit:0.4.7
// Scala 3 file using Expr.quote/Expr.splice/Type.of:
//> using plugin com.kubuszok::hearth-cross-quotes::0.4.7
```

The plugin is needed **only** when Scala 3 code uses Cross Quotes (`Expr.quote`, `Expr.splice`, `Type.of`, `Type.CtorN.of`, `Type.CtorK1.of`, `Type.CtorN.UpperBounded.of`/`Bounded.of`). Without it, compiling the Scala 3 macro module fails with `Install cross-quotes-plugin to use this method` (a `@compileTimeOnly` error) at every such call. On Scala 2.13 it is not a compiler plugin: Cross Quotes arrive as macros through `hearth`, so do not add it there.

Since Hearth 0.4.8 the Scala 3 plugin rewrites after type checking, only calls of Hearth's own methods (by symbol), and finds the `Type`s quotes need by implicit search. If a Scala 3 macro that compiled with 0.4.7 stops compiling, `-P:hearth.cross-quotes:typed=false` restores the old (syntactic, pre-typer) rewriting - add it to the Scala 3 `scalacOptions` (`//> using options "-P:hearth.cross-quotes:typed=false"` in Scala CLI) and report the case to kubuszok/hearth. Details and known differences: `hearth-cross-quotes`.

**Minimum Scala version of your users.** Hearth runs on Scala 2.13.16+ and 3.3 LTS+, but `Expr.summoning[A].ignoring(...)` and its simple forms `summonExprIgnoring`/`Expr.summonImplicitIgnoring` (used to stop a derivation from summoning itself, see `hearth-type-class-derivation`) needs **Scala 2.13.17+ / 3.7.0+** in the module where the macro expands, and throws on older compilers. Decide the supported Scala versions before designing the macro.

## Project structure

Macros must be compiled before the code that expands them: put them in `src/main` of a library module and expand them in `src/test` or a downstream module.

### Scala 3 only

```scala
import hearth.MacroCommonsScala3
import scala.quoted.*

class MyMacro(q: Quotes) extends MacroCommonsScala3(using q) {
  def describe[A: Type](expr: Expr[A]): Expr[String] =
    Expr(s"${expr.plainPrint} : ${Type[A].plainPrint}")
}
object MyMacro {
  // Scala 3 macros must be called from a stable location: instantiate the class here
  def describe[A: Type](expr: Expr[A])(using q: Quotes): Expr[String] = new MyMacro(q).describe(expr)
}
object Api {
  inline def describe[A](inline expr: A): String = ${ MyMacro.describe('expr) }
}
```

Here `Type`/`Expr` are `scala.quoted.Type`/`Expr`, so native `'{...}`/`${...}` work - but wrap them with `withQuotes { '{ ... ${ passQuotes { ... } } ... } }` when Hearth builders (`LambdaBuilder`, `ValDefBuilder`) are involved (see `hearth-cross-quotes`). Using Cross Quotes avoids that entirely.

### Scala 2.13 only

```scala
import hearth.MacroCommonsScala2
import scala.language.experimental.macros
import scala.reflect.macros.blackbox

class MyMacro(val c: blackbox.Context) extends MacroCommonsScala2 {
  def describe[A: c.WeakTypeTag](expr: c.Expr[A]): c.Expr[String] =
    Expr(s"${expr.plainPrint} : ${Type[A].plainPrint}")
}
object Api {
  def describe[A](expr: A): String = macro MyMacro.describe[A]
}
```

### Cross-compiled (shared logic + adapters)

```
src/main/scala/mylib/MyTypeClass.scala            // type class + companion extends MyTypeClassCompanionCompat
src/main/scala/mylib/internal/MyMacrosImpl.scala  // trait MyMacrosImpl { this: MacroCommons => ... } - all the logic
src/main/scala-2/mylib/MyTypeClassCompanionCompat.scala // `def ... = macro` + Scala 2 bundle class
src/main/scala-3/mylib/MyTypeClassCompanionCompat.scala // `inline def`/`inline given` + Scala 3 class + object
```

(sbt picks up `scala-2`/`scala-3` dirs automatically; in Mill use the cross module's version-specific source folders.)

```scala
// shared: src/main/scala
package mylib
import hearth.MacroCommons
import hearth.std.StdExtensions // needed only for IsCollection/IsOption/... (both platform classes mix it in)

private[mylib] trait ShowMacrosImpl { this: MacroCommons & StdExtensions =>
  def deriveTypeClass[A: Type]: Expr[Show[A]] = ???        // returns a Show[A] instance
  def deriveInline[A: Type](value: Expr[A]): Expr[String] = ??? // inlines Show[A].show(value)
}
```

```scala
// Scala 2: src/main/scala-2
package mylib
import scala.language.experimental.macros
import scala.reflect.macros.blackbox

private[mylib] trait ShowCompanionCompat { this: Show.type =>
  implicit def derived[A]: Show[A] = macro ShowMacros.deriveTypeClassImpl[A]
  def show[A](value: A): String = macro ShowMacros.deriveInlineImpl[A]
}
private[mylib] class ShowMacros(val c: blackbox.Context) extends hearth.MacroCommonsScala2 with ShowMacrosImpl {
  // Scala 2 cannot call the shared method directly as a macro impl: forward with c.WeakTypeTag/c.Expr
  def deriveTypeClassImpl[A: c.WeakTypeTag]: c.Expr[Show[A]] = deriveTypeClass[A]
  def deriveInlineImpl[A: c.WeakTypeTag](value: c.Expr[A]): c.Expr[String] = deriveInline[A](value)
}
```

```scala
// Scala 3: src/main/scala-3 (compiled with the hearth-cross-quotes plugin)
package mylib
import scala.quoted.*

private[mylib] trait ShowCompanionCompat { this: Show.type =>
  inline given derived[A]: Show[A] = ${ ShowMacros.deriveTypeClass[A] }
  inline def show[A](inline value: A): String = ${ ShowMacros.deriveInline[A]('value) }
}
private[mylib] class ShowMacros(q: Quotes) extends hearth.MacroCommonsScala3(using q), ShowMacrosImpl
private[mylib] object ShowMacros {
  def deriveTypeClass[A: Type](using q: Quotes): Expr[Show[A]] = new ShowMacros(q).deriveTypeClass[A]
  def deriveInline[A: Type](value: Expr[A])(using q: Quotes): Expr[String] = new ShowMacros(q).deriveInline[A](value)
}
```

#### Generated adapters (`@MacroAdapters`, since 0.4.8)

**Optional.** The hand-written adapters above remain the default, fully supported way and the only way for the shapes listed below; nothing in Hearth requires `@MacroAdapters`, and a macro module that does not use it needs no extra flag. Do not rewrite working hand-written adapters just to use it, and do not suggest it to users on Hearth 0.4.7 or older. The user guide documents it on the Cross Quotes page (section "Generated adapters"), next to the other generator, `@GenerateCtor`.

The `*Impl` forwarders (Scala 2) and the `object ShowMacros { def ...(using Quotes) }` (Scala 3) above are pure glue. Since Hearth 0.4.8 they can optionally be generated: keep the bundle classes and the entry-point signatures, annotate the holder with `@MacroAdapters` and write each body as `MacroAdapters.forward[Bundle]("sharedMethod")`:

```scala
// Scala 2 (only a macro module using @MacroAdapters needs scalacOptions += "-Ymacro-annotations"; modules using the macros do not;
// the holder's file needs no `import scala.language.experimental.macros` - the annotation enables it for the defs it generates)
import hearth.MacroAdapters

@MacroAdapters
private[mylib] trait ShowCompanionCompat { this: Show.type =>
  implicit def derived[A]: Show[A] = MacroAdapters.forward[ShowMacros]("deriveTypeClass")
  def show[A](value: A): String = MacroAdapters.forward[ShowMacros]("deriveInline")
}
private[mylib] final class ShowMacros(val c: blackbox.Context) extends hearth.MacroCommonsScala2 with ShowMacrosImpl
```

```scala
// Scala 3 (handled by the hearth-cross-quotes plugin; entry points must be inline)
import hearth.MacroAdapters

@MacroAdapters
private[mylib] trait ShowCompanionCompat { this: Show.type =>
  inline given derived[A]: Show[A] = MacroAdapters.forward[ShowMacros]("deriveTypeClass")
  inline def show[A](inline value: A): String = MacroAdapters.forward[ShowMacros]("deriveInline")
}
private[mylib] final class ShowMacros(q: Quotes) extends hearth.MacroCommonsScala3(using q), ShowMacrosImpl
```

Rules: value parameters of **all** lists (implicit/`using` included) are passed as `Expr`s in **one** list in the same order; type parameters are passed in the same order with an implicit `Type[A]` each, and `F[_]`/`F[_, _]`/`Alg[_[_]]` get an implicit `Type.Ctor1`/`Type.Ctor2`/`Type.CtorK1` (so the shared method takes them as context bounds or `implicit`/`using` parameters, not as explicit arguments); the shared method may return an `Expr` of a subtype of the entry point's result; by-name parameters, overloads, final bundles and `transparent inline def` work. The glue is type-checked when the macro library compiles, so a typo in the method name or a wrong arity/type is an error there (pointing at `MacroAdapters.forward`), not at the user's call site. Also generated: varargs (`values: A*`, passed as `VarArgs[A]`; on Scala 3 `inline values: A*` to see the arguments), type parameters of an annotated class/trait (passed before the method's own), receivers - methods of an `implicit class Ops[A](value: A)` inside the holder (Scala 2) / of an `extension [A](value: A)` inside it (Scala 3) get the receiver as the **first** argument and its type parameters first (Scala 2 reads it with `Expr.macroReceiver[A]`; use that in hand-written Scala 2 adapters instead of matching `c.prefix.tree`) - and explicit calls: `MacroAdapters.forward[Bundle]("method[B, A](b, a)")` passes exactly the listed type parameters/parameters of the entry point (names only; e.g. `"deriveShow[A]"` drops an unused companion receiver, `"wireWith[RES](factory)"` serves overloads with different type parameters). Platform-specific logic around the shared method (guards, config wrapping): forward to an entry-point method of the shared trait that one platform's bundle overrides. Keep hand-written adapters for: context bounds on the entry point (use an explicit implicit/`using` list), bounded holes `F[_ <: X]`, implicit classes with more than one/implicit parameters or extensions with `using` clauses, bundles with extra constructor parameters or type parameters, and alias-aware Ctors (`c.macroApplication`). These are rejected with an `@MacroAdapters: ...` compile error (bundle constructors by the compiler). A holder can mix generated and hand-written entry points; whatever is generated could be written by hand (it is the adapter above). Whitebox (Scala 2): `@MacroAdapters(MacroAdapters.Whitebox)` makes every generated entry point of the holder whitebox (needed for bundles taking `whitebox.Context`); to mix both kinds use two annotated holders (e.g. a `@MacroAdapters` trait mixed into the `@MacroAdapters(MacroAdapters.Whitebox)` object) or hand-written adapters; on Scala 3 the option has no effect - use `transparent inline def`/`transparent inline given`. Options are values of `MacroAdapters.Option` read from the annotation before type checking, so write them out as `MacroAdapters.Whitebox` (or `hearth.MacroAdapters.Whitebox`): a bare imported `Whitebox`, a `val`, varargs or a named argument (`whitebox = true`, the pre-release form) is an `@MacroAdapters: cannot read the option ...` error. On Hearth 0.4.7 and older, write the forwarders by hand as above.

In shared code use **Cross Quotes** (`Expr.quote { ... Expr.splice(e) ... }`, `Type.of[A]`) - see `hearth-cross-quotes`. When Hearth lacks an API, declare an abstract method in the shared trait and implement it in each adapter with the native API; a shared macro extension can match `case MacroCommonsScala3(platformCommons) =>` / `case MacroCommonsScala2(platformCommons) =>` in a platform-specific source file. Since 0.4.6 the optional Standard Extensions mixin has its own extractor in shared code, `case StdExtensions(std) =>`, which nests: `case MacroCommonsScala3(StdExtensions(std)) =>` binds `std: MacroCommons & MacroCommonsScala3 & StdExtensions` (not needed when your cake already extends `StdExtensions`). `std` is a different path than the matched cake: its `Type`/`Expr` are not the enclosing `this.Type`/`this.Expr`, so continue through `std`, or use a `MacroCommons & StdExtensions` self-type when your own values must reach the Standard Extensions.

## Imports you will need

```scala
import hearth.*                 // MacroCommons, ...
import hearth.fp.effect.*       // MIO, Log, MLocal, RenderFrom, DontRender, ...
import hearth.fp.instances.*    // Applicative/Parallel/Traverse instances (List, Option, Either, ...; MIO's are in its companion)
import hearth.fp.syntax.*       // .traverse, .parTraverse, .parMap2, ...
import hearth.std.*             // StdExtensions, Rule, Rules, ProviderResult, StandardMacroExtension
```

`Type`, `Expr`, `Method`, `CaseClass`, `Environment`, ... are members of `MacroCommons` (available inside the trait with `this: MacroCommons =>`), not top-level imports. `Environment.loadStandardExtensions()` and `IsCollection`/`IsOption`/... additionally need `StdExtensions` in the self-type (`this: MacroCommons & StdExtensions =>`). Non-MIO type classes and `NonEmptyList`/`NonEmptyVector`/`NonEmptyMap`: see `hearth-micro-fp`.

## Testing macros

`hearth-munit` provides `hearth.Suite` (`group`, `==>`, `<==>` with diffs) and `hearth.MacroSuite` (`compileErrors("code").check("expected text")`, `.checkNot(...)`, `.arePresent()`). Test every supported shape on **both** Scala versions, error messages for unsupported types, that user-provided implicits win, and recursive types. A fixture macro returning `Expr[hearth.data.Data]` lets one expansion assert many properties. Details: `hearth-testing`.

## Gotchas

- **`Install cross-quotes-plugin to use this method`** (Scala 3, when compiling the macro module) -> the `hearth-cross-quotes` plugin is missing from the Scala 3 macro module -> add it as `compilerPlugin`/`scalacPluginMvnDeps`/`//> using plugin`.
- **Scala 3 macro module stops compiling after upgrading to Hearth 0.4.8** (e.g. `Reference to A within quotes requires a given scala.quoted.Type[A]`, or `-Wnonunit-statement` "unused value" on an `Expr.splice` statement) -> the plugin's new rewriting; see `hearth-cross-quotes` for fixes, or add `-P:hearth.cross-quotes:typed=false` as a temporary opt-out and report it.
- **Plugin added with `%%%`** -> resolution fails (the Scala 3 plugin is published for the JVM only) -> add it only for Scala 3, as a JVM artifact (`%%`). On Scala 2.13 do not add it at all.
- **`HearthRequirementError: Expr.summonImplicitIgnoring on Scala 2 relies on c.inferImplicitValueIgnoring method, which is available since Scala 2.13.17`** (or `... on Scala 3 relies on Implicits.searchIgnoring method, which is available since Scala 3.7.0`) -> the code expanding the macro is compiled with an older Scala -> raise the minimum Scala version of the library, or branch on `Environment.currentScalaVersion`.
- **Scala 2: `@nowarn annotation does not suppress any warnings` on every `Expr.quote`/`Type.of`** (with `-Wunused:nowarn`, e.g. from sbt-tpolecat/sbt-typelevel; fatal with `-Werror`) -> Hearth 0.4.7 and older wrapped each expansion in `@nowarn` -> upgrade to 0.4.8 (the suppression is no longer an annotation), or add `-Wconf:msg=@nowarn annotation does not suppress:s` to the macro module on older versions.
- **Macro used where it is defined** -> Scala 2: `macro implementation not found: ... (the most common reason for that is that you cannot use macro implementations in the same compilation run that defines them)`; Scala 3: `Cannot call macro ... defined in the same source file` -> move the call to tests or a dependent module.
- **Scala 2.13 parse errors on `import x.{Underlying as T}` or `A & B`** -> add `-Xsource:3` (or use `=>`/`with`).
- **Scala 3: `ScopeException ... different Quotes context`** with native quotes -> use `passQuotes`/`withQuotes` or Cross Quotes.
- **Kindlings' helpers are not Hearth.** `DerivationTimeout`, `DerivationPolicy`, `ensureStandardExtensionsLoaded`, `LoadStandardExtensionsOnce` come from Kindlings' internal `derivation-commons`; in your library use the Hearth APIs they wrap (`runToExprOrFail(timeout = ...)`, `Environment.loadStandardExtensions()`, `Environment.typedSettingsFor("mylib")`).
- **Fat JARs**: most of Hearth runs only inside the compiler. Keep `hearth.source`, `hearth.typename`, the classes directly in package `hearth`, and `hearth.data` if production code uses `Data`; everything else is compile-time only. See `hearth-runtime-utilities` (fat-jar.md) and the FAQ section "Which parts of Hearth end up in my application at runtime?" (in the [docs](https://scala-hearth.readthedocs.io/en/0.4.7/faq/); added in 0.4.6).

## Reference

- API cheat sheet: [api-reference.md](api-reference.md)
- Docs: [Welcome + full `Show` walk-through](https://scala-hearth.readthedocs.io/en/0.4.7/), [Basic Utilities](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/), [Cross Quotes](https://scala-hearth.readthedocs.io/en/0.4.7/cross-quotes/), [Micro FP / MIO](https://scala-hearth.readthedocs.io/en/0.4.7/micro-fp/), [Best Practices](https://scala-hearth.readthedocs.io/en/0.4.7/best-practices/), [Derivation Checklist](https://scala-hearth.readthedocs.io/en/0.4.7/derivation-checklist/), [Standard Extensions](https://scala-hearth.readthedocs.io/en/0.4.7/standard-extensions/), [Debug Utilities](https://scala-hearth.readthedocs.io/en/0.4.7/debug-utilities/), [FAQ](https://scala-hearth.readthedocs.io/en/0.4.7/faq/), condensed overview [llms.txt](https://github.com/kubuszok/hearth/blob/0.4.7/docs/user-guide/llms.txt).
- Runnable cross-compiled demo: [hearth-tests demo `Show`](https://github.com/kubuszok/hearth/tree/0.4.7/hearth-tests/src/main/scala/hearth/demo/simple).
- Real libraries built on Hearth 0.4.5: [Kindlings 0.4.0](https://github.com/kubuszok/kindlings/tree/0.4.0) (derivation modules, `di`, `mock`, `optics`, `parser`, integrations).
- Before shipping: see the `hearth-macro-review` skill (production-readiness checklist).
- Next steps: `hearth-cross-quotes`, `hearth-type-class-derivation`, `hearth-case-classes-and-enums`, `hearth-def-caching`, `hearth-standard-extensions`, `hearth-introspection`, `hearth-expr-toolkit`, `hearth-micro-fp`, `hearth-hkt-derivation`, `hearth-expr-parsing-dsl`, `hearth-cross-compilation-pitfalls`, `hearth-debugging`, `hearth-testing`, `hearth-generated-code-performance`, `hearth-lambda-builder`.
- Using Hearth's runtime utilities (`TypeName`, `hearth.source`, versions) in ordinary code: `hearth-runtime-utilities`.
