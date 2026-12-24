---
name: hearth-cross-quotes
description: >-
  Hearth Cross Quotes for Scala 2.13 + Scala 3 macros - Expr.quote, Expr.splice, Type.of, Type.Ctor1.of / Type.CtorN
  (apply, unapply, setA, setB, fromUntyped), Type.Lazy, passQuotes / withQuotes / withMacroEntryCtx for native
  Scala 3 quotes, and fixes for their errors - "forward reference to value", "':' expected but identifier found",
  errors at `<macro>:line:col`, "not found: value ..." from path-dependent `Underlying` types, "free type variable",
  ScopeException "different Quotes context" / "Expression created in a splice was used outside of that splice",
  "Install cross-quotes-plugin to use this method", Scala 3 -Wnonunit-statement "unused value" on Expr.splice, the
  -P:hearth.cross-quotes:typed=false opt-out. Use when writing or debugging quoted code in a Hearth macro.
license: Apache-2.0
metadata:
  library: hearth
  library-version: "0.4.7"
---

# Hearth Cross Quotes

`Expr.quote`/`Expr.splice`/`Type.of` let one quoted-code source compile on Scala 2.13 (rewritten into quasiquotes by a macro) and Scala 3 (rewritten into `'{}`/`${}` by the `hearth-cross-quotes` compiler plugin). The rewrite happens once, when the macro library compiles. Optional for single-version macros, recommended for cross-compiled ones.

**Version.** Written for Hearth 0.4.7. Check the version in the user's build (build.sbt / build.mill / project.scala `//> using dep`); if it differs, prefer the docs for that version: https://scala-hearth.readthedocs.io/en/0.4.7/cross-quotes/ (replace `0.4.7`).

Setup: the plugin is needed on Scala 3 only (`compilerPlugin("com.kubuszok" %% "hearth-cross-quotes" % "0.4.7")`, see `hearth-getting-started`).

**Scala 3 plugin since Hearth 0.4.8: rewriting after type checking, by symbol.** Only calls of Hearth's own `Expr.quote`/`Expr.splice`/`Type.of`/`Type.CtorN.of` (also `Bounded.of`/`UpperBounded.of`)/`Type.CtorK1.of` are rewritten; look-alikes (your own `object Expr { def quote ... }`) are compiled as written. The `Type[A]`/`Type.CtorN[F]` a quote needs for an abstract type is found by a regular implicit search, so any implicit `Type[A]` summonable there works (context bounds, implicit/`using` params, local implicits, `import e.Underlying as U` under any name). Up to 0.4.7 the plugin rewrote syntactically before type checking and guessed where `Type`s came from; `-P:hearth.cross-quotes:typed=false` brings that back (Scala 3 only) - a temporary opt-out, report an issue to kubuszok/hearth when it is needed. Details: https://scala-hearth.readthedocs.io/en/latest/cross-quotes/#how-the-scala-3-plugin-rewrites-cross-quotes

## Core usage

```scala
trait MyMacros { this: hearth.MacroCommons =>

  // Expr.quote: write the code you want generated; Expr.splice: weave an Expr into it
  def plusOne(e: Expr[Int]): Expr[Int] = Expr.quote(Expr.splice(e) + 1)

  // type parameters must come with a Type context bound - it is passed to the quote automatically
  def describe[A: Type](e: Expr[A]): Expr[String] = Expr.quote(Expr.splice(e).toString)

  // lambdas and local defs inside quotes are fine, also nested quote-in-splice
  def mapper[A: Type]: Expr[A => String] = Expr.quote { (a: A) => Expr.splice(describe[A](Expr.quote(a))) }
}
```

Rules:

- `Expr.splice` only **directly inside** an `Expr.quote`, and only on an `Expr`.
- Everything a quote references must exist at the **expansion site**: fully-qualified/global symbols, the quote's own locals, or spliced `Expr`s. Never macro-internal values (`??`, `Expr_??`, `Type`s, cases of your ADTs) - compute those outside the quote.
- Keep quotes small and simple; push logic into Scala code around them, or into a runtime helper method called from the quote.

## `Type.of` and type constructors

```scala
private object Types {               // or fields of the macro trait
  val StringT: Type[String] = Type.of[String]
  val OptionCtor: Type.Ctor1[Option] = Type.Ctor1.of[Option]
  val EitherCtor: Type.Ctor2[Either] = Type.Ctor2.of[Either]
  def ShowOf[A: Type]: Type[Show[A]] = Type.of[Show[A]]
}

def analyze[In: Type]: Expr[String] = Type[In] match {
  case Types.OptionCtor(a)      => import a.Underlying as A; Expr(s"Option of ${Type[A].plainPrint}")
  case Types.EitherCtor(l, r)   => Expr(s"Either of ${l.plainPrint} and ${r.plainPrint}")
  case t if t =:= Types.StringT => Expr("String")
  case _                        => Expr("unknown")
}
```

- `Type.CtorN.of` exists for N = 1..22; `.apply[A]` builds `Type[F[A]]` (needs `Type[A]` in scope), `.unapply` decomposes (also subtypes, via the base type, on both Scala versions). Bounded variants: `Type.Ctor1.UpperBounded.of[U, F]`, `Type.Ctor1.Bounded.of[L, U, F]`.
- Partial application: `Type.Ctor2.of[Either].setA[String]` (=> `Ctor1[Either[String, *]]`), `.setB[Int]` (=> `Ctor1[Either[*, Int]]`). Setters are named by parameter letter (`setA`, `setB`, `setC`, ...; there is no `setLast`, although older docs show it); apply several from the **back** (`setC`, then `setB`, then `setA`) so the letters stay stable.
- Untyped interop: `ctor.asUntyped`, `Type.Ctor1.fromUntyped[F](untyped)`; unknown constructors: `Type.decompose1[A]` (see `hearth-hkt-derivation`).
- **`Type.Ctor`** (since Hearth 0.4.8): the common supertype of every constructor evidence (`Type.CtorN` incl. `Bounded`/`UpperBounded`, `Type.CtorK1`, user-defined ones); by convention the constructor is the evidence type's **last type argument**. Cross Quotes use any implicit whose type extends it for that constructor in `Type.of`/`Expr.quote` (Scala 2 and Scala 3 typed rewriting, one rule: implicit params/vals of enclosing and outer methods, implicit members of enclosing classes, imports; a single built-in evidence wins, otherwise two candidates are an ambiguity error `several type constructor evidences of G are in implicit scope`). Constructors of kinds Hearth does not ship (`Alg[_[_], _]`, ...) are user-defined on top of it - see `hearth-hkt-derivation`.
- Compare types with `=:=`/`<:<`, never with `==` or backtick patterns: Scala 3 `Type`s do not override `equals`, so ``case `stringType` =>`` works on 2.13 and silently fails on 3.
- **Helper `Type`s in fields:** an eager `val X = Type.of[X]` is computed on every expansion, and is safe only because of *when* the enclosing object initializes (an object first touched inside an `Expr.splice` behaves like a `lazy val`); a plain `lazy val` is unsafe on Scala 3 (bound to the first splice that forces it). Use `Type.Lazy`:

```scala
private val StringType: Type.Lazy[String] = Type.Lazy(Type.of[String])
def m: Expr[String] = { implicit val S: Type[String] = StringType; Expr.quote("x") }
```

## Local type parameters inside splices

A method defined inside a quote may use its own type params in a splice (`def map[A, B](...) = Expr.splice { ... }`). Pass `Type.of[A]` **at the call site** where a helper expects implicit `Type`s:

```scala
Expr.quote {
  new Functor[F] {
    def map[A, B](fa: F[A])(f: A => B): F[B] = Expr.splice {
      mapBody[F, A, B](Expr.quote(fa), Expr.quote(f))(Type.of[A], Type.of[B])
    }
  }
}
```

Do not write `implicit val evA: Type[A] = Type.of[A]` for such an abstract `A` - there is nothing to materialize it from. Pass it at the call site, as above: helpers then use `Type[A]` as for any other type, also in their own quotes. For a higher-kinded one (`def traverse[G[_], A, B]`) pass `Type.Ctor1.of[G]` (Scala 2: since Hearth 0.4.7, for a `G` without bounds taking 1 or 2 type arguments). See `hearth-hkt-derivation`.

## Scala 3 `Quotes` scoping

- Each `Expr.splice` opens its own nested `Quotes`. An `Expr` created inside one splice must not be used in a sibling splice of the same quote ("Expression created in a splice was used outside of that splice", under `-Xcheck-macros`). For multi-method instances derive everything **before** the outer quote and call cached `def`s by name from each splice - see `hearth-def-caching`.
- Store results of builders (`LambdaBuilder...build`, `ValDefBuilder`) in a **`def`**, not a `val`, when they are later spliced into another `Expr.quote`; a `val` captures the outer `Quotes`. Same for `mio.unsafe.runSync` results.
- Native `'{...}`/`${...}` in a Scala 3-only macro that also uses Hearth builders: wrap each quote with `withQuotes { ... }` and each splice body with `passQuotes { ... }`. Not needed with Cross Quotes.
- Memoizing an `Expr` across splices (Scala 3-only code): `withMacroEntryCtx(expr)` builds it with the entry `Quotes`. In cross-compiled code do not memoize `Expr`s across splices: produce them from a `def` (re-evaluated per splice), or derive everything before the outer quote and call cached defs (`hearth-def-caching`). Keep helper `Type`s in `Type.Lazy`; `Type.Cache` is safe across splices only because it recomputes per splice scope.

## Gotchas

- **`forward reference to value X defined on line N extends over definition of value Y`** -> `implicit val t: Type[A] = Type.of[A]` makes the native summoner pick up the val being defined (older Hearth / abstract `A`). Since Hearth 0.4.0 (kubuszok/hearth#285) the defined val is excluded for statically-known types (fully for fields of objects/classes on Scala 2 since 0.4.4; sibling `implicit val` fields forcing each other on Scala 3 fixed in 0.4.1); otherwise compute it in a scope without the implicit: `private val AType = Type.of[A]` then `implicit val t: Type[A] = AType`, or take `[A: Type]`.
- **`':' expected but identifier found`** around `companionExpr_??: Expr_??` -> identifier ending with `?`/symbol char followed by `:` -> add a space: `companionExpr_?? : Expr_??`.
- **Scala 2 error at `.../<macro>:row:col`** (e.g. `expected ")" but found identifier`) -> the error is in the quasiquote Cross Quotes generated by printing your quote. Simplify that quote: move logic out, split nested blocks, call a runtime helper, avoid exotic syntax; enable logging (below) to see the generated source; report a minimal reproducer to kubuszok/hearth.
- **Expansion fails with generated code mentioning `someValue.Underlying`** / Scala 2 **`not found: value param`** -> a path-dependent type (`import param.tpe.Underlying as Field`) used inside a quote was not substituted. Move the quote into a helper with a regular type parameter: `def mk[F: Type](e: Expr[F]): Expr[...] = Expr.quote { ... }` and call `mk[Field](...)`. Report it if a plain context bound does not help.
- **`??`/`Expr_??` inside `Expr.quote`** (Scala 2 reification failures, e.g. `Option[MyImpl.this.??]`) -> compute the value in a `val` before the quote.
- **Scala 2 `object Trees is not a member of package scala.reflect.api`** with refined/structural types built in nested quotes -> construct the value in a runtime helper method and call it from the quote.
- **"is never used" warnings for implicit `Type`s needed only by a quote** (fatal under `-Xfatal-warnings`) -> put them in a named `def` annotated `@scala.annotation.nowarn("msg=is never used")`.
- **`Install cross-quotes-plugin to use this method`** (compile error in the Scala 3 macro module, from `@compileTimeOnly`) -> plugin missing on Scala 3.
- **Own `quote`/`splice`/`of` methods next to Cross Quotes (Scala 3)** -> since Hearth 0.4.8 the plugin rewrites only Hearth's own methods (by symbol), so look-alikes are fine. Before 0.4.8, or with `-P:hearth.cross-quotes:typed=false`, it rewrites syntactically and assumes `Type`, `Expr`, `Expr.quote` are the `MacroCommons` ones: mixing `scala.quoted.Type.of`/`'{}` with Cross Quotes in one file, or your own `quote`/`splice` methods, is undefined behaviour (often a compiler crash).
- **Scala 3 `-Wnonunit-statement`: "unused value of type A" on `Expr.splice(e)` used as a statement inside `Expr.quote`** (Hearth 0.4.8+) -> the lint runs while the code is still a call of `Expr.splice` -> write `val _ = Expr.splice(e)`.
- **Scala 3 `Reference to A within quotes requires a given scala.quoted.Type[A]`** (Hearth 0.4.8+) -> no implicit `Type[A]` (or `Type.CtorN[F]`) is summonable where the quote uses `A`, or two are ambiguous -> add a context bound / implicit parameter / `import x.Underlying as A`. For a type constructor `F` any implicit whose type extends `Type.Ctor` with `F` as its last type argument is used (also a `Type.CtorN.UpperBounded`/`Bounded` value, or a user-defined constructor evidence).
- **Scala 2: a macro called inside `Expr.quote` sees the abstract type parameter** (`Expr.quote(TypeName.derived[A].plainPrint)` gives `"A"`, also for an implicit provided by a macro) -> fixed in Hearth 0.4.8: `Expr.quote` puts the macro call back into the generated code, so it expands where the quote is spliced, with the actual types (as `inline` calls in Scala 3 quotes do). Not for non-public macros and `scala.reflect` tag materializers. With 0.4.7 and older build such calls by hand on Scala 2: `c.Expr[String](q"_root_.pkg.TypeName.derived[${Type[A].tpe}].plainPrint")`.
- **Scala 2: a macro called inside `Expr.quote` that reads its arguments fails while the macro library compiles** (config DSLs: `Expr.quote(Converter.derive(Expr.splice(config)))` -> the called macro's own error about `Expr.splice[...](config)`), **or `macro implementation not found`** when the called macro is defined in the same module as the quote -> fixed in Hearth 0.4.8: such calls are left as they are and expand where the quote is spliced, with the real arguments (as on Scala 3). On Scala 2 `Expr.quote` is now a macro returning a builder whose `apply` takes the body - `Expr.quote(...)`, `Expr.quote { ... }`, `Expr.quote[A](...)` are written as before. With 0.4.7 and older build such calls by hand with quasiquotes on Scala 2.
- **Scala 2 `type arguments [...] do not conform to ... bounds [V, E <: A[V] with B[V]]` in `Expr.quote`** (an intersection bound of the macro's type parameter) -> fixed in Hearth 0.4.8. On 0.4.7 and older keep a single bound on the shared method.
- **Scala 2 `parameter x$1 in anonymous function is never used`** where the macro expands, for `_ => ...` written inside `Expr.quote` -> fixed in Hearth 0.4.8. On 0.4.7 and older name the parameter and use it (`x => { val _ = x; ... }`).
- **`transparent inline` calls inside `Expr.quote` (Scala 3, Hearth 0.4.8+)** are expanded when the macro library compiles, not where the quote is spliced. Non-transparent `inline` is not affected.
- **A Scala 3 macro that compiled with Hearth 0.4.7 fails with 0.4.8** -> add `-P:hearth.cross-quotes:typed=false` to the Scala 3 `scalacOptions` (next to the plugin) to get the old rewriting back, and report the code to kubuszok/hearth.
- **Type aliases / type lambdas in `Type.CtorN.of`** (since Hearth 0.4.8, on both Scala versions): an alias
  (`type Swap[A, B] = Either[B, A]`), a kind-projector lambda (`Either[String, *]`, `Lambda[(a, b) => Map[b, a]]`) or a
  Scala 3 lambda (`[a, b] =>> Map[b, a]`) works, written in `of[...]` or passed for the macro's own `F`. `apply`/`unapply`
  use the alias's own parameter order; an alias ignoring a parameter (`type Const[A] = Int`) never matches. Before 0.4.8,
  `unapply` returned `None` for these on Scala 2, and the arguments in the wrong order for aliases/lambdas reordering
  their parameters (also on Scala 3 for lambdas). The lambda syntax differs between Scala versions, so in shared code
  prefer a named alias or the full constructor with `setA`/`setB`/... (applied from the back).
  For `Type.CtorK1`, a macro's own higher-kinded type parameter (`def derived[Alg[_[_]]]`) may stand for an alias or a
  kind-projector lambda fixing some arguments (`type L[F[_]] = Alg[F, String]`, `Lambda[F[_] => Alg[F, String]]`):
  `Type.CtorK1.of[Alg]` and `Alg` as a type argument inside `Expr.quote` keep the fixed arguments, and so does `Alg`
  applied inside the quote (`Alg[W]`) - for an alias, a kind-projector lambda (`Alg[*[_], String]`) and a Scala 3
  lambda (`[F[_]] =>> Alg[F, String]`). Kind-projector syntax is not available inside munit's `compileErrors`
  (`not found: type *`): test such shapes as ordinary code.
- **Scala 2 `Type.of[F[A, ?]]` in a method with type parameters became `F[A, Any]`** (the wildcard silently replaced) -> fixed in Hearth 0.4.8, also for aliases (`Either[A, ?]`, `List[? <: A]`), bounded and nested wildcards. On 0.4.7 and older create the type in a member without type parameters (e.g. `Type.of[F[Any, ?]]`) and replace the leading arguments; drop that workaround on 0.4.8.
- **`Type.CtorK1.of[L]` of an alias/lambda fixing or reordering parameters** (`type L[F[_]] = Alg[F, String]`): `unapply` works since Hearth 0.4.8 (it always returned `None` before) and checks the fixed argument.
- **`Type.CtorN.UpperBounded.of`/`Bounded.of` `.unapply`** matches only types whose arguments are within the bounds.
  Exceptions: on Scala 2 a bound which is an abstract type parameter with no `Type` of it in scope is not checked,
  and on Scala 3 a constructor from `fromUntyped` does not check the bounds - check `<:<` yourself there.
- Hearth before 0.4.1 broke `val List = Type.Ctor1.of[List]` (value named like the type) on Scala 2 - prefer distinct names (`ListCtor`) anyway.

## Debugging the rewrite

```scala
// Scala 3
scalacOptions += "-P:hearth.cross-quotes:logging=true"           // or a |-separated list of files
// Scala 2.13
scalacOptions += "-Xmacro-settings:hearth.cross-quotes.logging=true"
```

Instead of `true` you can pass a `|`-separated list of `File.scala`, `File.scala:line` or `File.scala:line:col` (not a comma-separated one: the compiler splits `-Xmacro-settings` on commas). Prints how each quote was rewritten while compiling the macro library. Clean before recompiling, incremental compilation does not re-run it for unchanged files.

## Reference

- [Cross Quotes docs](https://scala-hearth.readthedocs.io/en/0.4.7/cross-quotes/) (limitations, known issues), [passQuotes/withQuotes](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#passquotes-and-withquotes-scala-3-only), [Type.Cache/Type.Lazy](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#typecache-and-typelazy), [FAQ](https://scala-hearth.readthedocs.io/en/0.4.7/faq/).
- More pitfalls: `hearth-cross-compilation-pitfalls`.
