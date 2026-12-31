---
name: hearth-case-classes-and-enums
description: >-
  Hearth data-type introspection and construction for Scala 2.13 / Scala 3 macros - CaseClass.parse,
  caseFieldValuesAt, construct / parConstruct, primaryConstructor and the Method builder chain (Method.fold, default
  values, Arguments), copyMethod, annotations on fields (annotationsOfType,
  Annotations.parse with argument by parameter name and valueOrDefault), SingletonValue (case objects, parameterless Scala 3 enum cases, Java
  enum values), Enum.parse with matchOn / parMatchOn (sealed traits, Scala 3 enums, Java enums, Enumeration, union
  types with TypeTest), NamedTuple, JavaBean. Use when a macro reads fields of case classes (encoders, Show, Eq),
  constructs them (decoders), or dispatches on subtypes; also for "the type test for E.A cannot be checked at
  runtime" warnings and "is a singleton, use SingletonValue instead of CaseClass".
license: Apache-2.0
metadata:
  library: hearth
  library-version: "0.4.7"
---

# Hearth: case classes, enums, singletons, named tuples

Hearth's views over data types. All `parse` methods return `ClassViewResult[V]` (`.toOption`, `.toEither` with the reason) - use the reason as the `Rule.yielded(...)` message.

**Version.** Written for Hearth 0.4.7. Check the version in the user's build (build.sbt / build.mill / project.scala `//> using dep`); if it differs, prefer the docs for that version: https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#class (replace `0.4.7`).

Imports: `hearth.fp.effect.*`, `hearth.fp.instances.*`, `hearth.fp.syntax.*`; code lives in `trait X { this: MacroCommons => }`.

## Reading fields (encoder style)

```scala
def showCaseClass[A: Ctx]: MIO[Rule.Applicability[Expr[String]]] =
  CaseClass.parse[A].toEither match {
    case Left(reason) => MIO.pure(Rule.yielded(reason))
    case Right(cc) =>
      cc.caseFieldValuesAt(ctx[A].value).toList          // ListMap[String, Expr_??], declaration order
        .parTraverse { case (name, field) =>             // parTraverse: report ALL failing fields
          import field.{Underlying as Field, value as fieldExpr}
          Log.namedScope(s"Field $name: ${Type[Field].prettyPrint}") {
            deriveRecursively[Field](using ctx[A].nest(fieldExpr)).map(r => Expr.quote(Expr.splice(Expr(name)) + "=" + Expr.splice(r)))
          }
        }
        .map(parts => Rule.matched(joinWithCommas(parts)))
  }
```

- `caseFieldValuesAt(expr, visibility = AtCallSite)` returns only fields accessible at the expansion site (pass `Everywhere` / `Anywhere` to change). Keys are declared names on both Scala versions. A field it leaves out (`private val b`) means the type cannot be derived here: fail with an error naming the field - never read it with `Anywhere` or `productElement(i)` (both get around its visibility, and the encoder would then disagree with the decoder, which cannot pass it either).
- `cc.caseFields: List[Method]`, `cc.primaryConstructor: Method`, `cc.nonPrimaryConstructors`; `param.tpe`, `param.index`, `param.hasDefault`, `param.defaultValue: Option[Method]`, `param.annotations`, `param.isByName`, `param.isVararg` come from `cc.primaryConstructor.totalParameters.flatten`.
- Zero-field case classes are valid (`caseFieldValuesAt` is empty) - handle them.

## Constructing (decoder style)

Simplest: `construct`/`parConstruct` with one callback per constructor parameter:

```scala
cc.parConstruct[MIO] { param =>
  import param.tpe.Underlying as Field
  decodeField[Field](param.name).map(_.as_??)            // MIO[Expr_??]; must be an Expr of the param's type
}  // MIO[Option[Expr[A]]] - None when the primary constructor is not public: report it as an error
// This overload checks `Everywhere`; pass `CaseClass.ConstructField[MIO](...)` with `visibility = AtCallSite` to
// allow e.g. `private[pkg]` constructors visible at the expansion site. An Expr_?? whose type is not a subtype of the
// parameter type throws "Upcasting can only be done to type proved to be super type!" (not a failed MIO).
```

**Private constructors are a feature, not an obstacle.** `final case class Email private (value: String)` usually has a
smart constructor (`Email.from`) that validates or normalizes. `construct` gives `None` for it (default `Everywhere`;
`AtCallSite` also `None` unless the expansion site may call `new Email(...)`, e.g. the companion) - report an error or
call the smart constructor. Never pass `visibility = Anywhere` to "fix" it, and never fall back to Scala 3's
`Mirror.ProductOf[A].fromProduct`: it builds such values from anywhere, bypassing the smart constructor (a known Scala 3
bug, slated to be fixed - contributors.scala-lang.org threads 7586 and 7529).
Only `construct`/`parConstruct` check visibility: building through `cc.primaryConstructor` + `Method.fold`/builder chain
does not - check `cc.primaryConstructor.isAvailable(AtCallSite)` first, or the compiler rejects the generated code with
a raw "constructor ... cannot be accessed" error.

When some arguments may be omitted (use default values) or you want an `Either` error instead of an exception, drive the constructor `Method` yourself; arguments are a `Map[String, Expr_??]`, omitted parameters with defaults use the default:

```scala
val args: Map[String, Expr_??] = Map("name" -> nameExpr.as_??)   // "age" has a default
cc.primaryConstructor.fold(
  onInstance = _ => sys.error("never called for constructors"),
  onTypes    = _ => Map.empty,   // never called for constructors: class type arguments come from Type[A]
  onValues   = _ => args
) match {
  case Right(built) => import built.Underlying as R; built.value.upcast[A]   // R <:< A
  case Left(error)  => Environment.reportErrorAndAbort(error)                // e.g. missing / ill-typed argument
}
```

**Wide case classes:** never put a field's `try`/`if` fallback directly in the constructor's argument list (quadratic size, "Method too large" at a few dozen fields); decode each field in a local `def` and pass plain values - see `hearth-generated-code-performance` (`wide-types.md`).

Arguments are type-checked: an `Expr[Any]` for an `Int` field is rejected - keep each field's own type (see the helper-method trick below). Update one field of an existing value with `cc.copyMethod()` (`Option[Method.OnInstance.Of[A]]`): apply the instance, then (for a generic case class) the type arguments, then only the changed arguments, then `build()`. It is `None` for `sealed abstract case class`, vararg case classes, or an inaccessible `copy` (default `visibility = AtCallSite`).

## Annotations on fields and types

Read arguments by **parameter name** with `Annotations.parse` (since 0.4.7) - never by position: positions change with named arguments and defaults.

```scala
// final class fieldName(val name: String, val ignoreCase: Boolean = false) extends scala.annotation.StaticAnnotation
param.annotationsOfType[fieldName].headOption.map(Annotations.parse(_)) match {
  case Some(Right(parsed)) =>
    val name: Either[String, String] = parsed.argument[String]("name").flatMap(_.valueOrDefault)
    val ignoreCase: Either[String, Boolean] = parsed.argument[Boolean]("ignoreCase").flatMap(_.valueOrDefault)
  case Some(Left(error)) => // not a constructor call (e.g. a Java annotation)
  case None              => // no @fieldName
}
```

`Annotations.parse(ann): Either[String, ParsedAnnotation]` gives `tpe` (the exact annotation type, also when matched by a supertype via `annotationsOfType[Base]`), `isOfType[Ann]`, `constructor` and `arguments: ListMap[String, Existential[ParsedAnnotationArgument]]` - one per constructor parameter, in declaration order, written or not. `parsed.argument[A](name)` is `Left` if there is no such parameter or its type is not a subtype of `A`. Per argument: `valueExpr` (as written, `None` if left to the default), `defaultExpr`, `valueOrDefaultExpr`, and evaluated with `semiEval`: `value` / `default: Either[String, Option[A]]`, `valueOrDefault: Either[String, A]` (`Left` with the reason, e.g. a reference to a class of the module being compiled - surface it as a derivation error, don't drop it). Varargs are `Seq[A]`. Generic annotations and secondary constructors work.

**Use `valueOrDefault`, not `value`**, unless you are on Scala 3 only: the Scala 2 compiler loses information (and warns about each such annotation). On 2.13.16 a named argument that is not a literal, and every argument of a 2nd parameter list, come back as left to their default; on 2.13.17+ an omitted argument holds the default's value, so it looks written. Scala 3 keeps everything.

Since 0.4.8, on both Scala versions: annotations come in declaration order without the compiler's internal ones; a case class field's `param.annotations` include the ones the compiler moves to the field or accessor (`@transient`, `@(Ann @field)`, `@(Ann @getter)` - no need to inspect the class members with the native API); `param.inheritedAnnotations` / `method.inheritedAnnotations` give the annotations of the overridden members (`@description` on a trait's `def name` for `case class Dog(name: String) extends Animal`), kept out of `annotations` so you decide whether they apply.

`Type[A].annotations`, `Type[A].typeAnnotations` (annotated types like `Int @ann`), `hasAnnotationOfType[Ann]`. The lower-level `Annotations.constructorArguments(ann)` / `decodedConstructorArguments(ann)` return the arguments as they appear in the tree (on Scala 3 including default-getter calls), by position - prefer `parse`.

## Singletons

`SingletonValue.parse[A]` / `SingletonValue.unapply(tpe)` match case objects, parameterless Scala 3 enum cases, plain objects, Java enum values and `Enumeration` values; `sv.singletonExpr: Expr[A]` references the value, typed with the singleton type `A` (on Scala 2 before 0.4.8 an `Enumeration` value's reference was typed `E.Value`, so assigning it to `E.X.type` needed a cast). Give them their **own rule before the case-class rule** - `CaseClass.parse` rejects them with "... is a singleton, use SingletonValue instead of CaseClass". `Expr.singletonOf[A]` is a shortcut.

## Sum types: `Enum`

```scala
Enum.parse[A].toEither match {
  case Left(reason) => MIO.pure(Rule.yielded(reason))
  case Right(enumm) =>
    enumm.parMatchOn[MIO, String](ctx[A].value) { matched =>   // matched: Expr_??<:[A] narrowed to the child
      import matched.{Underlying as Child, value as childExpr}
      deriveRecursively[Child](using ctx[A].nest(childExpr))
    }.flatMap {
      case Some(matchExpr) => MIO.pure(Rule.matched(matchExpr))
      case None            => MIO.fail(MyError.NoChildren(Type[A].prettyPrint))
    }
}
```

- Handles sealed traits/classes, Scala 3 `enum`s, Java enums (all constants in declaration order, also for an enum
  read from a class file - no need to touch its constants first), `scala.Enumeration` (its non-private `val`s, in declaration order since 0.4.8 - also from the classpath, where Scala 3
  used to find none for a Scala-2-compiled one like `BigDecimal.RoundingMode`; not `var`s; the object itself:
  `Type.prefixObject[A]` (0.4.8), after `isEnumeration`, upcast to `Enumeration` with `import obj.Underlying as O; obj.value.upcast[Enumeration]`) and (Scala 3) union types whose members are distinguishable at runtime (or have a user-provided `scala.reflect.TypeTest`, see below). `matchOn` is the fail-fast variant; `parMatchOn` aggregates errors from all children.
- `enumm.directChildren: ListMap[String, ??<:[A]]` (immediate subtypes; nested sealed traits appear as one child) is keyed by the subtype's **simple** name: same-named subtypes from different scopes collapse into one entry, and the key format changes to the full name in 0.5.0 - do not rely on it. `Type[A].directChildrenList` (`Option[List[(String, ??<:[A])]]`, since 0.4.1) keeps every child; `Type[A].directChildrenInOrder(ChildrenOrder.DeclarationWhenAvailable | ChildrenOrder.ByName)` gives a stable order. Derive discriminator names yourself (e.g. from the child type's name) instead of from the map keys. `enumm.exhaustiveChildren: Option[NonEmptyMap[String, ??<:[A]]]` (flattened leaves).
- **Which `matchOn`?** Start with `parMatchOn(value)(handle)`, the simplified version: one `case` per direct child, different code for each, nothing to configure. A nested sealed trait is one child; a recursive `handle` uses its instance or generates a nested `match`. Switch to `parMatchOn(value, cases)(handle)` (since 0.4.7) when the macro has to:
  - write the subtypes of nested sealed traits as if they were direct children -> `cases.expandAll`,
  - the same, but use the instance of a nested trait if one can be summoned -> `cases.expandWhere(nested => !hasInstance(nested))`,
  - apply code provided by users for chosen types, also intermediate ones -> `cases.withCasesFor(types)`,
  - generate one piece of code for several subtypes -> `cases.groupWhere(...)`,
  - make the same decisions in a decoder/schema/generator, without a value -> `cases.toList`,
  - pick the result type after all the cases are handled -> `matchCases(cases)`,
  - support several subtypes with the same simple name, or a non-abstract sealed class as the matched type (`MatchError`s in the simplified version).

  In macros for type classes of `F[_]` use `cases` on `F[A]` with the method's real type parameter `A` (see `hearth-hkt-derivation`), not on a placeholder like `F[Any]` or a marker type: subtypes impossible for the placeholder (`IntOnly extends F[Int]`) have no case, and Scala 2 rejects such patterns anyway.

  Do not reach for `cases` by default: with unconfigured `enumm.cases` an ordinary hierarchy gets the same `match`, with more code around it.
- **`Enum.Cases`** (since 0.4.7): `enumm.cases` is the split into cases as a value, which needs no expression to match on. `enumm.casesInOrder(ChildrenOrder.ByName)` is the same in a build-independent order.
  - `.expandWhere(nested => Boolean)` / `.expandAll`: replace nested sealed types with their children, recursively. In type class derivation expand those **without** a summonable instance - see `hearth-type-class-derivation`.
  - `.withCasesFor(types)`: own cases for explicitly given types (user's overrides); whatever they cover is removed, the narrower ones are matched first.
  - `.groupWhere(subtype => Option[String])`: subtypes with the same group name share one case.
  - `.toList` (`Enum.Case[A]`: `name`, `subtypes`; in the order of children, also for unions), `.caseOf[B]`, `.unsupportedReason` (why there would be no `match`, for decoders/schemas). A child that is also a subtype of another case (`case class X() extends Root with Nested`) is not listed on its own unless passed to `withCasesFor`.
  - `enumm.parMatchOn(value, cases) { case Enum.Matched.Subtype(c, matched) => ...; case g @ Enum.Matched.Group(c, value) => ... }`. A group's value is an `Expr[A]`; use `g.valueAs[B]` (`Some` if all subtypes are `B`) or `g.valueAsUnion` (Scala 3 only, `None` on Scala 2). Separate names for alternatives are not possible in Scala.
  - `enumm.parMatchCases(cases)(handle)`: only the `MatchCase`s, when the type of the `match` depends on all results.
  - `(par)matchOn(value, cases)` returns `F[Either[String, Expr[B]]]` and `(par)matchCases` `F[Either[String, NonEmptyVector[MatchCase[R]]]]`. `Left` is the reason why there is no `match`; Hearth neither reports nor throws it, pass it to your own error (`MIO.fail(...)`).
  - It contains every subtype, also the same-named ones. Prefer it over flattening by hand with `directChildren`/`exhaustiveChildren`.
  - **Non-abstract `sealed class`**: its own instances are none of its children. By default that is the `Left` above. With `cases.withRemainders(tpe => Enum.RemainderPolicy.Handle)` the handler gets them as `Matched.Subtype(c, v)` with `c.isRemainder`: use the routine for classes that are not sealed (`CaseClass.parse`, `JavaBean.parse`), never the full recursive derivation (still a sealed type - endless). Decide per type: `Handle` if that routine supports it, otherwise `Fail`; `Skip` (a `MatchError` at runtime) only when the user of your macro asked for it.
- For decoders, build the child from its name: iterate the children, use `SingletonValue.unapply` for singletons and the case-class path for the rest, and emit a `match` on the discriminator string: one `MatchCase.eqValue(Expr(name))` per child plus a final `MatchCase.typeMatch[String]()` arm that reports the unknown discriminator (`MatchCase.matchOn` adds no default arm, so without it an unknown value is a runtime `MatchError`).
- Unions whose members a class test cannot distinguish (`List[Int] | List[String]`) are accepted only with a user-provided `scala.reflect.TypeTest` per member; `Type[A].unionRefusalReason` tells the user which ones (use it in the error). On Scala 2 `isUnionType` is always `false`.

Tuples are never an `Enum` (on Scala 3.8+ `*:` is sealed, but its subclasses are not cases to dispatch on). Since
Hearth 0.4.6 every Scala 3 tuple is a `CaseClass`: `*:` chains (`Int *: String *: EmptyTuple`, `Int *: (String,
Boolean)` - flattened) and tuples of more than 22 elements get a synthetic constructor and case fields `_1`..`_N`
(built with `TupleN` / `Tuple.fromArray`, read with `productElement`), so a Kindlings-style `GenericTuples` workaround
is not needed. `EmptyTuple` is a `SingletonValue`. `Type[A].isCaseClass` stays `false` for them (it is the raw `case`
flag) - parse with `CaseClass.parse`, don't gate on `isCaseClass`. `copyMethod()` is `None` for generic tuples. Before
0.4.6 `CaseClass.parse` of those was a `Left`.
Recursive aliases are parsed as the tuple they stand for, too (Scala 3, since 0.4.6): `type R = (Int, Option[R])` is a
`CaseClass` with `_2: Option[R]` (the recursive mention stays a field type), likewise a recursive `*:` chain alias and
a recursive named-tuple alias (`NamedTuple`); `Type[R] =:= (Int, Option[R])`. Not yet: recursive aliases with type
parameters (`type R[A] = (A, Option[R[A]])`).

## Named tuples (Scala 3.7+)

`NamedTuple.parse[A]` -> `nt.fields: List[(String, ??)]`, `nt.primaryConstructor`, `nt.construct[F](CaseClass.ConstructField[F](param => ...))`. `Type[A].isNamedTuple` is `false` on Scala 2. Put the named-tuple check **before** the value-type rule (named tuples are opaque types, which the opaque-type `IsValueType` provider may unwrap).

## Gotchas

- **`the type test for E.A cannot be checked at runtime` at the user's call site** (fatal with `-Werror`; `@nowarn` in your source does not help) -> generated `y.isInstanceOf[E.A]` for a parameterless Scala 3 enum case (erased to `E`). Rules comparing two values (Eq, Order, diff) must check `SingletonValue.unapply(Type[Child])` and compare with `eq` against `sv.singletonExpr`; only case-class children get `isInstanceOf`. Single-dispatch `matchOn` is safe.
- **Scala 2 `not found: value param` / `value field`** -> `Field` from `import param.tpe.Underlying as Field` used inside `Expr.quote`. Move that quote into a method with a real type parameter: `def wrap[F: Type](e: Expr[F]): Expr[...] = Expr.quote(...)`.
- **"Upcasting can only be done to type proved to be super type!"** -> `expr.upcast[B]` only widens; narrow with `.asInstanceOf[B]` inside `Expr.quote` (needs `Type[B]`).
- **`MIO[Option[Expr[A]]]` ignored** -> `construct` returns `None` for an inaccessible constructor; turn it into a readable error (private constructor, private subtype).
- **Two subtypes with the same simple name collapse into one** (e.g. `Outer.Green` and a top-level `Green`) -> `directChildren` keys by simple name -> use `enumm.cases` with `matchOn(value, cases)` (since 0.4.7) or `directChildrenList`, and build unambiguous names. `matchOn(value)` without `cases` misses the other subtype (`MatchError`) until 0.5.0.
- **`MatchError` for an instance of a non-abstract `sealed class`** -> `exhaustiveChildren` lists only its children -> `matchOn(value, enumm.cases.expandAll)`, which does not ignore it.
- **Sealed trait with no children** -> `Enum.parse` is `Incompatible` ("has no direct children"); report it instead of generating an empty match.
- **Child types of generic sealed traits** -> Hearth reapplies the parent's type arguments to children; do not reconstruct child types by name.
- **Before Hearth 0.4.4, Scala 3 enum cases from `directChildren` summoned `Mirror.Sum`/had no `ValueOf`** (kubuszok/hearth#395) - upgrade if you summon `Mirror`/`ValueOf` for children.
- **Hearth 0.4.7 and older: `caseFields` read the companion's members** -> on Scala 3 a `transparent inline` macro called from an inferred-type `val` of the case class's own companion fails with `CyclicReference: Recursive value a needs type`, and a companion member named like a field (`object Foo { val a = ... }`) is listed as a second case field (Scala 3) and flagged `isConstructorArgument` (both versions) -> fixed in 0.4.8 (kubuszok/hearth#590); on older versions give the companion `val` an explicit type, or filter `caseFields` by `primaryConstructor` parameter names.
- **Recursive data types** (`case class Tree(children: List[Tree])`) loop or blow up the method size unless each case class/enum body is a cached `def` - see `hearth-def-caching`.
- **Value classes / opaque types** are better handled by `IsValueType` (unwrap/wrap) than as one-field case classes - see `hearth-standard-extensions`.

## Reference

- Docs: [Class views](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#class), [Method / calling methods](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#method), [annotations](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#reading-annotation-arguments), [union types](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#union-types-scala-3-only).
- Kindlings 0.4.0: [FastShowPretty case class rule](https://github.com/kubuszok/kindlings/blob/0.4.0/fast-show-pretty/src/main/scala/hearth/kindlings/fastshowpretty/internal/compiletime/rules/FastShowPrettyHandleAsCaseClassRule.scala), [enum rule](https://github.com/kubuszok/kindlings/blob/0.4.0/fast-show-pretty/src/main/scala/hearth/kindlings/fastshowpretty/internal/compiletime/rules/FastShowPrettyHandleAsEnumRule.scala), decoder construction in [circe DecoderMacrosImpl](https://github.com/kubuszok/kindlings/blob/0.4.0/circe-derivation/src/main/scala/hearth/kindlings/circederivation/internal/compiletime/DecoderMacrosImpl.scala), two-value enum comparison in [cats-derivation rules](https://github.com/kubuszok/kindlings/tree/0.4.0/cats-derivation/src/main/scala/hearth/kindlings/catsderivation/internal/compiletime/rules).
