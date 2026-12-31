---
name: hearth-getting-started
description: >-
  Hearth (com.kubuszok hearth, Scala macros standard library) setup and project structure for writing Scala 2.13
  and/or Scala 3 macros - sbt, Mill and Scala CLI coordinates, the hearth-cross-quotes compiler plugin for Scala 3,
  MacroCommons / MacroCommonsScala2 / MacroCommonsScala3, shared macro trait plus thin per-version adapters (`def
  ... = macro`, `inline def ... = ${ ... }`, or generated from one shared file with @CrossMacroBundle and @CrossMacro
  since 0.4.8),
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

#### Generated entry points (`@CrossMacroBundle`, `@CrossMacro`, since 0.4.8)

**Optional.** The hand-written bundles and adapters above remain fully supported and are the only way for the shapes listed below; nothing in Hearth requires the annotations, and a macro module that does not use them needs no extra flag. Do not rewrite working hand-written adapters just to use them, and do not suggest them to users on Hearth 0.4.7 or older. The user guide documents them on the Cross Quotes page (section "Generated entry points"), next to the other generator, `@GenerateCtor`.

With them, a cross-compiled macro is **one shared source file** - no per-version bundle classes or adapters:

```scala
// src/main/scala (shared). Scala 2: the module defining the trait/entry points needs scalacOptions += "-Ymacro-annotations"
// (modules using the macros do not; no `import scala.language.experimental.macros` needed). Scala 3: the cross-quotes plugin.
import hearth.*

@CrossMacroBundle
private[mylib] trait ShowMacros { this: MacroCommons =>
  def deriveTypeClass[A: Type]: Expr[Show[A]] = ...
  def deriveInline[A: Type](value: Expr[A]): Expr[String] = ...
}

private[mylib] trait ShowCompanionCompat { this: Show.type =>
  @CrossMacro
  implicit def derived[A]: Show[A] = CrossMacroBundle[ShowMacros](_.deriveTypeClass[A])
  @CrossMacro
  def show[A](value: A): String = CrossMacroBundle[ShowMacros](_.deriveInline[A](value))
}
```

`@CrossMacroBundle` generates the bundle classes in the trait's companion (Scala 2: `class Bundle(val c: blackbox.Context)` and `WhiteboxBundle`, with `m$crossMacro` forwarders; Scala 3: `final class Bundle(q: Quotes)`). `@CrossMacro` turns the def into `def ... = macro ShowMacros.Bundle.deriveTypeClass$crossMacro[A]` on Scala 2 and into an `inline def` on Scala 3 (`implicit` becomes `using`, every parameter becomes `inline`, so the macro sees arguments as written, like on Scala 2; the implementation goes to the holder object or the companion of a class/trait holder).

Rules: the entry point passes **all** its parameters to the bundle method, **in order, in the same parameter lists** (implicit ones too - the bundle method takes them as an ordinary list of `Expr`s), with any type arguments; no reordering, dropping or computing arguments (add a bundle method that takes them as they are). The bundle method takes `Expr[X]` per parameter (`VarArgs[X]` for `xs: X*`, passed as plain `xs`; `Expr[X]` for by-name `=> X`), `Type[A]` (context bound or implicit) per type parameter, `Type.Ctor1[F]`/`Type.Ctor2[F]`/.../`Type.CtorK1[Alg]` implicitly for higher-kinded ones, and returns `Expr` of the result (or of a subtype). Entry points may be in objects, classes (class type parameters can be passed), traits (e.g. `XxxCompanionCompat` mixed into companions for implicit scope) and implicit classes - there the receiver is passed **first**: `_.toJson[A](value, config)` (Scala 2 reads it with `Expr.macroReceiver[A]`, which also works in hand-written Scala 2 adapters instead of matching `c.prefix.tree`; Scala 3 turns the method into an extension method next to the implicit class) - in the bundle's file, other files or other modules. A receiver that is only syntax (`implicit class ShowDerived(companion: Show.type) { @CrossMacro def derived[A]: Show[A] = CrossMacroBundle[ShowMacros](_.deriveTypeClass[A]) }`) is simply left out - only the receiver may be omitted. In a class/trait/object holder the first argument may be `this` - the object the macro is called on (`c.prefix` on Scala 2, `'this` on Scala 3), typed as the holder with its type parameters (`Holder.type` for an object; in a trait with a self-type `this: Named =>` also as `Named`, Hearth 0.4.8+) - which is how DSL builders carrying configuration in type parameters (Chimney-style `TransformerInto[From, To, Cfg]`) pass themselves: `@CrossMacro def withField(v: Int): Builder[From, Cfg] = CrossMacroBundle[BuilderMacros](_.withField[From, Cfg](this, v))`. `this` goes into the first parameter list even when it is implicit: `def transform(implicit tc: X)` -> `_.transform(this, tc)`. A bundle method may declare supertypes of what the entry point passes (`dsl: Expr[WithRuntimeDataStore]`, `value: Expr[Any]`) - no `asInstanceOf`/`upcast` needed, trees pass unchanged and `expr.tpe` keeps the argument's own type (for `this` possibly a singleton type: widen via `UntypedType.typeConstructor`/`typeArguments`). Scala 3.9.0 can crash ("Cyclic reference involving trait CrossQuotesModule") compiling code that creates a bundle compiled earlier (another module, or an incremental/disk-cached build of the same one) - fixed for 3.9.1; clean the module if it appears. Parameter types using the holder trait's own type aliases work. Scala 3-only files may also annotate a `given` (becomes `inline given`), a top-level def or a method in an `extension` block (receiver first). The bundle method may be declared in the annotated trait or inherited from its parents, so big logic traits can stay unannotated: `@CrossMacroBundle private[mylib] trait ShowMacros extends ShowMacrosImpl with ShowRules { this: MacroCommons => }` (extend them - members of a self-type `this: ShowMacrosImpl =>` are invisible to the selection, by Scala's rules). `@nowarn` inside an annotated trait works (plain scalac loses it in macro-annotated classes under `-Wmacros:after`; Hearth re-registers it). Whitebox: `CrossMacroBundle[ShowMacros].whitebox(_.method(...))` (Scala 2 `WhiteboxBundle`, Scala 3 `transparent inline`); whitebox and blackbox entry points can be mixed in one object. The body is typed through `CrossMacroBundle.Selection` (where `Expr[A]` is `A`), so IDEs that do not expand annotations/run the plugin still check method names, argument and result types; mistakes are reported once, where they are written, and shape mistakes as `@CrossMacro: ...` errors with the same text on both versions.

Shared source means one definition: an entry point cannot be implicit on one version only; on Scala 3 `@CrossMacro implicit def` becomes `implicit inline def` (not `inline given`) and every parameter becomes `inline` - hand-write a Scala 3 adapter only for non-inline parameters (a Scala 3-only file can use `@CrossMacro given`). Scala 2 limits (Scala 3 is more permissive, so write shared code for Scala 2): forwarders are generated only for public, non-overloaded methods (declared or inherited), whose `Expr`/`VarArgs`/`Type`/`Type.CtorN` are written literally (no aliases/prefixes) when declared in the annotated trait (inherited ones are read from types; bounded type parameters are not supported there) - otherwise `@CrossMacro: m of Bundle cannot be called by an entry point: <reason>`; a type argument of the bundle method must be a type parameter of the entry point (or its class) or a type without type arguments (`Int`, not `List[A]`). Keep hand-written adapters for: context bounds on the entry point (write an implicit list), bounded holes `F[_ <: X]`, bundle traits with type parameters, bundles with extra constructor parameters, alias-aware Ctors / anything reading `c.macroApplication`. The annotations are matched by name on Scala 3, so do not rename them in imports; import them at the top of the file - `-Wunused:imports` counts them as used (Hearth 0.4.8+), except an import inside the body of a class/trait with entry points (the generated implementations live in its companion). Scala 2 compiler bugs to know (not Hearth's): with `-Ymacro-annotations` a local case class shadowing an enclosing block's local case class resolves to the outer one - enable the flag with `Compile / scalacOptions` only (not tests, unless they define entry points); "unable to find the outer accessor symbol" when a closure is passed to a per-version self-type trait's method and the call needs a materialized applied `Type` - bind that `Type` with an explicit `implicit val` first. On Scala 3.9 call an abstract bundle method implemented by a self-type mixin as `this.method(...)`. The 0.4.7 cross-quotes plugin broke macros used from another file of the same compilation ("X is already defined"); fixed in 0.4.8. Do not name the trait `Bundle`/`WhiteboxBundle` (the generated classes' names). Scala 2 macro modules need scala-reflect on the compile classpath (Hearth declares it `provided`): sbt `"org.scala-lang" % "scala-reflect" % scalaVersion.value % Provided`, Scala CLI `//> using dep org.scala-lang:scala-reflect:<version>`. Make the bundle trait `private[mylib]` - the generated bundle classes copy its access, so macro implementations stay out of the public API. Self-type components other than `MacroCommons`/`StdExtensions` (`this: MacroCommons & MyHelpers =>` - write `&`, Scala 2.13 reads it under `-Xsource:3` and Scala 3.10 no longer parses `with` in types) are mixed into the generated bundles. Such a helper is seen with its platform-declared types (on Scala 3 `quoted.Expr`/`quoted.Type`, not the cake's `Expr`/`Type`), so put members typed with `Expr`/`Type` in a shared trait instead and override them in a version-specific bundle that extends it. Version-specific bundles (Hearth 0.4.8+): a `@CrossMacroBundle` trait self-typed `MacroCommonsScala2` (methods may take `c.Expr`/`c.WeakTypeTag`) or `MacroCommonsScala3` (`quoted.Expr`/`quoted.Type`) works with `@CrossMacro` entry points using the same `CrossMacroBundle[T](_.m(...))` syntax and the same compile-time checks - but it and its entry points are single-version code that does **not** cross-compile: keep them in `scala-2/`/`scala-3/` sources; the shared trait self-typed `MacroCommons` is what cross-compiles. Mix both: a shared bundle with abstract members, overridden by a version-specific `@CrossMacroBundle` extending it (entry points call the shared methods), plus per-version methods called only from per-version entry points. On Scala 2, IDEs that do not expand macro annotations may flag entry points of a version-specific bundle; the compiler checks them correctly. Debug: `-Xmacro-settings:hearth.crossMacro.debug` (Scala 2), `-P:hearth.cross-quotes:logging=true` (Scala 3). On Hearth 0.4.7 and older, write bundles and adapters by hand as above.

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
