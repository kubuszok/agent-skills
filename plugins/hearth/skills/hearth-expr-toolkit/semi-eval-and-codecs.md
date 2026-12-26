# semiEval, semiQuote and codecs - reference (Hearth 0.4.7)

Verified against the 0.4.7 sources ([Exprs.scala](https://github.com/kubuszok/hearth/blob/0.4.7/hearth/src/main/scala/hearth/typed/Exprs.scala), [ExprCodecDerivation.scala](https://github.com/kubuszok/hearth/blob/0.4.7/hearth/src/main/scala/hearth/typed/ExprCodecDerivation.scala), the `SemiEval` objects in [ExprsScala2.scala](https://github.com/kubuszok/hearth/blob/0.4.7/hearth/src/main/scala-2/hearth/typed/ExprsScala2.scala) / [ExprsScala3.scala](https://github.com/kubuszok/hearth/blob/0.4.7/hearth/src/main/scala-3/hearth/typed/ExprsScala3.scala)) and compile-checked with Scala 3.3.7 and 2.13.16.

## Signatures

```scala
Expr(value)                                             // Expr.apply[A: ExprCodec](value: A): Expr[A]
Expr.unapply(expr) / expr.value                         // Option[A], via ExprCodec[A].fromExpr
expr.semiEval                                           // Either[NonEmptyVector[String], A]
expr.semiEval(overrides)                                // overrides: UntypedType => Existential[EvalOverride]
Expr.semiQuote(value)                                   // needs Type[A]; Either[String, Expr[A]]
Expr.semiQuote(value, overrides)                        // overrides: UntypedType => Existential[QuoteOverride]
type EvalOverride[A]  = Option[Expr[A] => Either[String, A]]   // EvalOverride(f) / EvalOverride.none[A]
type QuoteOverride[A] = Option[A => Either[String, Expr[A]]]   // QuoteOverride(f) / QuoteOverride.none[A]
ExprCodec.derived[A]                                    // Scala 3: inline def derived[A](using Type[A]); Scala 2: macro
trait ExprCodec[A] { def toExpr(value: A): Expr[A]; def fromExpr(expr: Expr[A]): Option[A] }
```

Overrides are keyed by the **widened** type of each sub-tree (`semiEval`) or by the static type being quoted
(`semiQuote`) and are consulted before the built-in logic; compare keys with `=:=` (`tpe =:= UntypedType.fromTyped[X]`).
An override for `X` replaces evaluation of the whole `X`-typed sub-tree.

## Built-in `ExprCodec`s

| Types | Direction | Notes |
|---|---|---|
| `Null`, `Unit`, `Boolean`, `Byte`, `Short`, `Int`, `Long`, `Float`, `Double`, `Char`, `String` | both | `fromExpr` only for constants |
| `BigInt`, `BigDecimal`, `StringContext` | both | |
| `java.lang.Class[A]`, `ClassTag[A]` | both | need `Type[A]`; `fromExpr` reads `classOf[A]` / `ClassTag[A](...)` of the same `A`, and the class must be loadable |
| `Array[A]`, `IArray[A]` (Scala 3), `Seq[A]`, `List[A]`, `Nil.type`, `Vector[A]`, `Set[A]`, `Map[K, V]` | both | need `ExprCodec` and `Type` of elements |
| `Option[A]`, `Some[A]`, `None.type`, `Either[L, R]`, `Left[L, R]`, `Right[L, R]` | both | |
| `hearth.data.Data` | both | `fromExpr` uses `semiEval` |
| `HearthVersion`, `JDKVersion`, `ScalaVersion`, `LanguageVersion`, `Platform` | both | (the docs say one-way; the sources implement `fromExpr` on both Scala versions) |

`ExprCodec.derived` and `semiQuote` use a fixed built-in list: the primitives, `String`, `BigInt`, `BigDecimal`,
`Data`, and `Seq`/`List`/`Vector`/`Set`/`Option`/`Map`/`Either` whose elements are themselves in that list.

## What `semiEval` evaluates

- Literals; arithmetic, comparison, bitwise and boolean operators on primitives; `String +`.
- Objects on the classpath (`None`, `Nil`, your `object`s) and their members (`Settings.default`, `Cfg.create(42)`, chains).
- Constructor calls (`new Foo(...)`), method calls on evaluable receivers (overloads, varargs, named and default
  arguments), methods reached through implicit value classes (`StringOps`, `RichInt`: `"abc".capitalize`, `1.max(2)`), methods inherited by objects (`Predef`).
  0.4.7 and older call a same-named method of the underlying type instead when there is one (`s.split('.')`,
  `s.contains('.')` on `String`), failing with `Method 'split' invocation failed: argument type mismatch` (inside a
  lambda: when it is applied); fixed in 0.4.8, older versions need `s.split("\\.")` / `s.indexOf('.') >= 0`.
- Blocks of `val`s (including compiler-generated ones), `isInstanceOf`/`asInstanceOf`, synthesized `ValueOf`.
- Lambdas of any arity (Scala 3; up to 22 on Scala 2) whose body has no loops, `try`, `return`, assignments, local
  definitions or (since 0.4.8; before also no `if`/`match` at all) extractor patterns - the body runs when the
  function is applied; if it fails then, the function throws an exception whose message lists the reasons (0.4.8).
- Since 0.4.8: `s"..."`/`raw"..."` (Scala 3; Scala 2 rewrites them itself), `if`, `match` with literal, type
  (`case i: Int`), wildcard/binder, alternative (`case 'a' | 'e'`) and stable-identifier (`case None`) patterns and
  guards, short-circuit `&&`/`||`.
- Since 0.4.8: `PartialFunction` literals (`{ case "a" => "b" }` typed as a `PartialFunction`) evaluate to a real
  `PartialFunction`: `isDefinedAt` is true only where a case (with its guard) matches, so `applyOrElse`/`lift`/`orElse`
  work as at runtime; cases with an extractor pattern are refused upfront. 0.4.7 and older refuse every literal (Scala 2
  with an empty `Cannot semi-evaluate statement: `), so keep the runtime fallback for them.
- References to immutable local `val`s outside the tree are replaced by their right-hand side - Scala 3 always (so the
  non-`inline` arguments of an `inline def` are evaluable); since 0.4.8 also local `lazy val`s, `implicit val`s and
  `given` aliases, and on Scala 2 too (0.4.7 and older: `Cannot semi-evaluate expression: x` on Scala 2 and for lazy
  vals/givens on Scala 3, so drop workarounds that inline such locals by hand). A self-referencing one gives
  `Cannot semi-evaluate x: its definition refers to itself`.
- Since 0.4.8: a `val`/`lazy val`/`given`/`implicit val` of an `object` or a default argument compiled together with
  the expansion, through its right-hand side, when the tree is available: Scala 3 with `-Yretain-trees`; Scala 2 when
  the typer has typed the right-hand side in the same run - always for a file type-checked earlier (path order), and in
  the same or a later file only when it was typed in place before the expansion: a literal (`val p = "..."`, typed to
  infer its type as soon as something refers to it, or an ascribed literal typed earlier in the same file). An
  ascribed `val` not typed yet, a rewritten right-hand side (`List("a", "b").mkString`) there, or a file an
  incremental build did not recompile are refused - so the same code may evaluate on Scala 2 and be refused on
  Scala 3; tell users of compile-time validation to keep such values in a dependency or in `final val` literals. Zinc does not track the right-hand side, so prefer `inline` definitions when the value must
  follow edits.
- Since 0.4.8 (Scala 3): `expr.value`/`Expr.unapply` with the built-in codecs also see through the inline proxy val of
  a non-`inline` argument or extension receiver (`extension (sc: StringContext) inline def lit(...)`), like `semiEval`.
- Java enum values and other Java static fields (`java.math.RoundingMode.FLOOR`, `java.io.File.separator`), also
  qualified and nested in other expressions - e.g. an annotation argument read with `Annotations.parse(ann)` and `valueOrDefault`.

## What it refuses (and the messages)

| Message (prefix) | Cause |
|---|---|
| `Cannot semi-evaluate <name>: <Class> is compiled together with the code expanding the macro, so it cannot be loaded at compile time` | class/object from the module where the macro expands (also when stale class files exist, so clean and incremental builds agree). A `final val` without a type ascription (`final val pattern = "^[a-z]+$"`) has a literal type and is evaluated from it - `Module.pattern` and `ValueOf[Module.pattern.type]` (e.g. refined's `MatchesRegex[Module.pattern.type]`) - on Scala 2 always, on Scala 3 since 0.4.7; `final val pattern: String = ...` is refused unless its tree is available (0.4.8, see above). Since 0.4.8, for a `val`/`given`/default argument the message adds a hint: Scala 3 "(its right-hand side is used instead when the compiler keeps its tree, e.g. with -Yretain-trees)", Scala 2 "(... when its file was type-checked earlier in the same run)" |
| `Cannot semi-evaluate <name>: it is a var, and its value at compile time is not its value at runtime` | `var` member; since 0.4.8 also a local `var` |
| `Cannot semi-evaluate <name>: it is a parameter of <method>, so its value is only known at runtime` | 0.4.8; before: `Cannot semi-evaluate expression: <name>` |
| `Cannot semi-evaluate <name>: its definition refers to itself` | 0.4.8: a followed `lazy val`/`given` cycle |
| `Cannot semi-evaluate a lambda whose body uses a while loop` (`a try`, `a return`, `an assignment`, `a class definition`, `a local definition`, `a match with an extractor pattern`; 0.4.7 and older also `an if`, `a match`) | unsafe lambda body |
| `Cannot semi-evaluate a partial function whose body uses a match with an extractor pattern` (or another unsafe construct) | 0.4.8: a `PartialFunction` literal whose cases cannot be matched at compile time |
| `No case of the match matched <value>` | 0.4.8: an evaluated `match` without a matching case (the runtime `MatchError`) |
| `Cannot semi-evaluate statement: ...` / `Cannot semi-evaluate expression: ...` | `def`, class ... in a block, or any unsupported tree |
| `Cannot semi-evaluate ...: the compiler failed with ...` | 0.4.8: the compiler threw while the tree was inspected (e.g. `CyclicReference`); before, the exception aborted the macro |
| `Cannot resolve module: ...`, `Cannot resolve class for constructor: ...`, `Cannot resolve enum value: ...` | class not on the compiler's classpath |
| `Method 'm' threw: ...`, `Constructor threw: ...` | the evaluated code threw |
| `Method 'apply' invocation failed: argument type mismatch` | Scala 2 in 0.4.5 and older (fixed in 0.4.6): a factory call with exactly one vararg element (`List("a")`, `Vector(1)`, `Map(k -> v)`); two or more elements and `Seq(x)` work |
| `Method 'split' invocation failed: argument type mismatch` (also `contains`, ...) | 0.4.7 and older (fixed in 0.4.8): a value-class method (`StringOps.split(Char)`) called on the underlying `String`, which has a same-named method; use `split("\\.")` there |
| `No method 'm' with N parameters found on ...`, `Cannot invoke method ...` | reflection could not find a matching method (0.4.7 and older on Scala 3 also when an applied evaluated lambda's body failed) |
| `Cannot semi-evaluate ...: reflection failed with java.lang.LinkageError ...` | a method signature mentions a class that cannot be loaded |

All failures are aggregated in the `NonEmptyVector`. `fromExpr` of a derived codec throws them away (`toOption`) - call
`semiEval` yourself when you want to show users why their value is not compile-time evaluable.

## `semiQuote` / `ExprCodec.derived`

Order: override -> built-in list above -> `SingletonValue` (reference to the object/enum case) -> `CaseClass`
(fields via `productElement`, rebuilt with the primary constructor: `new demo.Config(...)`) -> `Enum` (singleton
children matched by value, others by the value's runtime class; the result is upcast to the parent). Otherwise
`Left("Cannot semi-quote value of type <T>")` (also `Unknown return type for field ...`, `Failed to construct ...`,
`No child of <T> matches runtime class ...`).

`ExprCodec.derived[A]`:

- traverses `A` (case-class fields, enum children) and, for every nested non-built-in type `F`, searches an implicit
  `ExprCodec[F]` at the macro call site and `semiEval`s it into an override - in practice only instances reachable
  from user code, never the local implicits of your macro;
- `toExpr` = `semiQuote` with those overrides; failure aborts compilation with
  `ExprCodec.derived[<A>].toExpr failed: <reason>`;
- `fromExpr` = `Expr.semiEval(expr, overrides).toOption`.

## `TypeCodec`

```scala
trait TypeCodec[U] { def toType[A <: U](value: A): Type[A]; def fromType[A](tpe: Type[A]): Option[Existential.UpperBounded[U, Id]] }
Type(value)          // Type.apply[A](value: A)(implicit TypeCodec[A]): Type[A]
Type.unapply(tpe)    // Type.unapply[A](tpe: Type[A])(implicit TypeCodec[A]): Option[A]
```

| Types | Direction |
|---|---|
| `Null`, `Unit`, `Boolean`, `Byte`, `Short`, `Int`, `Long`, `Float`, `Double`, `Char`, `String` | both (`Type.IntCodec`, `Type.StringCodec`, ...; also as implicits in `TypeCodec`) |
| `Tuple1`..`Tuple22`, Scala 3 `*:` tuples | both |
| `Option`, `Some`, `None.type`, `Either`, `Left`, `Right` | both |
| objects on the classpath (`ModuleCodec`, chosen for any `A <: Singleton`) | both |
| `Array`, `Seq`, `List`, `Nil.type`, `Vector`, `Map`, `Set`, `Class`, `ClassTag` | `toType` only |

Because the object codec matches any singleton type, `val t: Type[5] = Type(5)` resolves to it and produces
`java.lang.Integer`; keep the expected type wide (`Type[Int]`).
