# `Type` API reference (Hearth 0.4.7)

Verified against [Types.scala](https://github.com/kubuszok/hearth/blob/0.4.7/hearth/src/main/scala/hearth/typed/Types.scala).
"Ext" = extension method on `Type[A]` (`Type[A].isCaseClass`); "Companion" = `Type.isCaseClass[A]`. Most methods
exist in both forms; the **companion-only** ones are marked - writing them as extensions fails with
`value ... is not a member of Type[A]`.

On an existential `tpe: ??` only `shortName`, `fqcn`, `plainPrint`, `prettyPrint`, `runtime*Print` and `asUntyped`
are available directly; for anything else go through the carried `Type`: `tpe.Underlying.isCaseClass`, or
`import tpe.Underlying as X` and `Type[X].isCaseClass`.

## Printing

| Ext | Result | Notes |
|---|---|---|
| `shortName` | `"Function1"` | no package, no type arguments |
| `fqcn` | `"scala.Function1"` | not an identity - `Box[Int]` and `Box[String]` share it; read from the printed type, so a path-dependent `outer.Inner` gives `"outer.Inner"` |
| `symbolFullName` (since 0.4.8) | `Some("com.example.Outer.Inner")` | the symbol's full name in source form, also for `outer.Inner`; aliases dealiased (opaque types and abstract members keep their name), objects/enum cases/Java enum constants named, package objects and Scala 3 `$package` skipped; `None` for type parameters, unions, intersections |
| `plainPrint` | `"scala.Function1[scala.Int, java.lang.String]"` | stable; use for keys/messages that are compared |
| `prettyPrint` | same with ANSI colours | logs and errors only |
| `runtimePlainPrint(fn)` / `runtimePrettyPrint(fn)` / `runtimeShortPrint(fn)` | `Expr[String]` | `fn: ?? => Option[Expr[String]]` substitutes parts (e.g. type parameters known only at runtime) |

Type lambdas print as `[F[_], A] =>> Body` on both versions since Hearth 0.4.6 (bounds only when non-trivial; before:
`({type λ[..] = ..})#λ` on Scala 2, `Arity3[_$1 >: Nothing <: Any] => ...` on Scala 3). Build one with
`UntypedType.lambdaOver(body, params)` (params: markers or type parameters; type constructors give `F[_]` params).

Scala 3 polymorphic function types (since Hearth 0.4.6): `Type[A].isPolyFunction` (false on Scala 2); they print as in
source (`[A] => A => scala.collection.immutable.List[A]`, also inside type arguments), `fqcn` is `scala.PolyFunction`,
and their `apply` is listed in `methods` (`[A](x$1: A): R`) - decompose and call them through the `Method` API (`fold`
emits `f.apply[T](x)` / `f.apply[T].apply(x)` as the compiler version needs), identically on 3.3 through 3.10.
Refined types print the same on Scala 2 and 3 since 0.4.6: members as declared, dealiased (`Alg {\n  type T =
java.lang.String\n}`, `type T <: Hi`, `def m[B](b: B): R`, `val v: V`), and a refinement's `fqcn` is the refined
type's name (before: the whole printed refinement; Scala 3 printed aliases as `type T >: S <: S`).
A companion object's type (`Type[Foo.type].methods`) lists the generated case-class `apply` on Scala 3 too since 0.4.6
(as on Scala 2).

## Predicates (`Boolean`, both forms)

| Group | Methods |
|---|---|
| Built-ins | `isPrimitive` (incl. `Unit`), `isArray`, `isIArray` (Scala 3), `isJvmBuiltIn` (primitives, `String`, arrays, `java.lang.*`), `isInJavaLangPackage`, `isTypeSystemSpecial` (`Any`, `AnyRef`, `AnyVal`, `Null`, `Nothing`) |
| Shapes | `isProperType` (since 0.4.7: `false` for type constructors like `List` or `F[_]` and wildcards - check it before summoning `TC[X]` for an `X` from `typeArguments`), `isTuple` (also `*:` on Scala 3), `isNamedTuple` (Scala 3.7+), `isFunction` (also classes extending `FunctionN`), `isContextFunction` (Scala 3), `isUnionType` (Scala 3), `isIntersectionType` (since 0.4.8: `A & B` / `A with B`, not refinements), `isOpaqueType` |
| Classes | `isClass`, `notJvmBuiltInClass`, `isPlainOldJavaObject` (non-abstract, non-sealed, non-enum class - case classes too), `isJavaBean` / `isJavaBean(visibility)` (POJO, not an object, accessible nullary constructor) |
| Modifiers | `isAbstract`, `isFinal`, `isTrait`, `isSealed`, `isObject`, `isVal` (singleton type of a value, e.g. parameterless enum case) |
| Wildcards (since 0.4.8) | a wildcard `? <: A` (e.g. a Scala 3 `typeArguments` element of `List[? <: A]`) is not a class: the Classes, Modifiers and case/enum predicates and `isProperType` are all `false` for it on both versions (before 0.4.8 Scala 3 answered for the upper bound - `isCaseClass` was `true` for `? <: MyCaseClass`) |
| Case/enums | `isCase`, `isCaseClass`, `isCaseObject`, `isCaseVal`, `isJavaEnum`, `isJavaEnumValue`, (a Scala 3 `enum ... extends java.lang.Enum` is not `isJavaEnum`: also accept `isSealed && !isVal && !isObject && <:< java.lang.Enum[?]`), `isEnumeration` (`scala.Enumeration` values) |
| Visibility | `isAvailable(Everywhere \| AtCallSite \| Anywhere)` |
| Relations | `Type[A] <:< Type[B]`, `Type[A] =:= Type[B]` (companion: `isSubtypeOf[A, B]`, `isSameAs[A, B]`); **companion-only** `Type.hasSameTypeConstructor[A, B]` |
| Unions (Scala 3) | `unionMemberRequiresTypeTest[B]`, `unionRefusalReason: Option[String]` |

## Navigation and metadata

| Method | Form | Result |
|---|---|---|
| `position` | both | `Option[Position]` of the definition |
| `getRuntimeClass` (ext) / `Type.classOfType[A]` (companion) | both | `Option[java.lang.Class[A]]` - `None` for types of the module being compiled, abstract types, type parameters |
| `Type.typeArguments[A]` | **companion-only** | `List[??]` |
| `parents`, `baseClasses` | both | `List[??]` (direct parents / linearization) |
| `directChildren` | both | `Option[ListMap[String, ??<:[A]]]` keyed by simple name (same-named children collapse) |
| `Type.directChildrenList[A]` | **companion-only** | `Option[List[(String, ??<:[A])]]` - keeps all children |
| `directChildrenInOrder(order)` | both | `ChildrenOrder.DeclarationWhenAvailable` or `ChildrenOrder.ByName` (same on both Scala versions) |
| `exhaustiveChildren` | both | `Option[NonEmptyMap[String, ??<:[A]]]` (leaves of nested hierarchies) |
| `companionObject`, `pseudoCompanionObject` | both | `Option[Expr_??]` (the latter also finds newtype objects) |
| `opaqueUnderlyingType` | both | `Option[??]` (always `None` on Scala 2) |
| `functionComponents`, `contextFunctionComponents` | both | `Option[(List[??], ??)]` |
| `annotations`, `annotationsOfType[Ann]`, `hasAnnotationOfType[Ann]` | both | annotations on the symbol (`@Ann class Foo`), matched with `<:<`; since 0.4.8 in declaration order on both versions, without `scala.annotation.internal.*` (Scala 3 used to reverse them and add `SourceFile`/`Child`) |
| `typeMember(name)` (since 0.4.8) | both | `Option[??]`: what the type member `name` is fixed to as seen from `A` (subclass, object, refinement, type argument); a higher-kinded member gives a type constructor for `Type.Ctor1.fromUntyped[F](m.Underlying.asUntyped)`; the singleton type `pd.type` of a value (on Scala 3 the type of a reference to a `val`) has the members of the value's type; `None` if missing or still abstract |
| `intersectionMembers` / `unionMembers` (since 0.4.8) | both | `Option[List[??]]`: members of `A & B` / `A with B` and of `A \| B` (unions only on Scala 3; `Null` kept, unlike `directChildren`) |
| `Type.intersectionOf(members)` / `Type.unionOf(members)` (since 0.4.8) | **companion-only** | `??` / `Option[??]` from a `NonEmptyList[??]` (`unionOf` is `None` on Scala 2) |
| `prefixObject` (since 0.4.8) | both | `Option[Expr_??]`: the object of which `A` (fully dealiased) is a member - `Obj` of `Obj.Value` (an `Enumeration`'s object; upcast after `isEnumeration`), of a type member `Obj.Type` (also inherited) and of a class `Obj.Inner`; `None` for a package prefix (top-level class, `Obj.type`), a non-object value (`holder.Inner`) or a projection (`Holder#Inner`) |
| `typeAnnotations`, `typeAnnotationsOfType[Ann]` | both | annotations in type position (`String @Ann`) |
| `Type.decompose1[A]` / `decompose2[A]` | **companion-only** | split `G[X]` / `G[X, Y]` when `G` is unknown (see `hearth-hkt-derivation`) |
| `primaryConstructor`, `defaultConstructor`, `constructors`, `methods`, `unsortedMethods`, `unsortedMethodsNamed(n)` | ext (companion: `Method.primaryConstructorOf[A]` etc.) | see [method-api.md](method-api.md) |
| `summonExpr`, `summonExprIgnoring(methods*)` | ext | `SummoningResult[A]`; `Ignoring` needs Scala 2.13.17+ / 3.7.0+ where the macro expands. Configured searches: `Expr.summoning[A]` (since 0.4.8, no `Type` syntax; see `hearth-type-class-derivation`) |
| `asUntyped`, `as_??`, `as_??<:[U]`, `as_??>:[L]`, `as_<:??<:[L, U]` | ext | untyped / existential forms |

## Memo and helper types

```scala
new Type.Cache[F]                      // get(Type[A]): Option[F[A]], put(Type[A], v), getOrPut(Type[A])(v)
Type.Lazy(Type.of[X])                  // computed on first use, in the macro-entry scope; converts to Type[X] implicitly
```

`Type.Cache` compares keys with `=:=` and, on Scala 3, also separates entries per `Expr.splice` scope (a miss just
recomputes). Keep it for a single expansion.
