---
name: hearth-hkt-derivation
description: >-
  Hearth polymorphic (higher-kinded, F[_] / kind * -> *) type class derivation in Scala 2.13 / Scala 3 macros -
  Functor, Foldable, Traverse, Contravariant, Applicative, ConsK, tagless-final algebras Alg[_[_]]. Covers
  Type.Ctor1.of[F] entry points (Scala 2 implicit c.WeakTypeTag[F[Any]]), Type.CtorK1, user-defined type constructors
  for other kinds (Type.Ctor, Type.Ctor.applyTypeArgs, Type.Ctor.Of, @GenerateCtor), Type.decompose1 + summoning
  TC[G] for an unknown field constructor, generating method bodies for their real type parameters (map[A, B],
  traverse[G[_], A, B]) instead of erasing them to F[Any], two-probe field classification, local type parameters inside
  Expr.splice, witness-type factories, and Scala 2 "free type variable" errors. Use when deriving a type class whose parameter is a type constructor.
license: Apache-2.0
metadata:
  library: hearth
  library-version: "0.4.7"
---

# Hearth HKT (polymorphic) derivation

Deriving `TC[F[_]]` (e.g. `Functor[F]`) differs from `TC[A]`: methods have their own type params (`map[A, B]`), field types must be classified relative to the parameter, and nested constructors need `TC[G]` summoned for a `G` known only during expansion.

**Version.** Written for Hearth 0.4.7. Check the version in the user's build (build.sbt / build.mill / project.scala `//> using dep`); if it differs, prefer the docs for that version: https://scala-hearth.readthedocs.io/en/0.4.7/cross-quotes/#local-type-parameters-in-splices (replace `0.4.7`).

## Entry points

```scala
// shared: trait FunctorMacrosImpl { this: MacroCommons & StdExtensions =>
//   def deriveFunctor[F[_]](FCtor: Type.Ctor1[F]): Expr[cats.Functor[F]] = ... }

// Scala 2 bundle: Type.Ctor1.of[F] needs an implicit c.WeakTypeTag[F[Any]] (or Type[F[Any]]) parameter on the
// bundle method; it is found by the type constructor F, any value-parameter name works
class FunctorMacros(val c: blackbox.Context) extends MacroCommonsScala2 with FunctorMacrosImpl {
  def deriveFunctorImpl[F[_]](implicit ft: c.WeakTypeTag[F[Any]]): c.Expr[cats.Functor[F]] =
    deriveFunctor[F](Type.Ctor1.of[F])
}
// Scala 2 API: def derived[F[_]]: cats.Functor[F] = macro FunctorMacros.deriveFunctorImpl[F]

// Scala 3
class FunctorMacros(q: Quotes) extends MacroCommonsScala3(using q), FunctorMacrosImpl {
  def mkCtor1[G[_]](using scala.quoted.Type[G]): Type.Ctor1[G] = Type.Ctor1.of[G] // rewritten by the plugin
}
object FunctorMacros {
  def deriveFunctorImpl[F[_]: Type](using q: Quotes): Expr[cats.Functor[F]] = {
    val m = new FunctorMacros(q); m.deriveFunctor[F](m.mkCtor1[F])
  }
}
// Scala 3 API: inline def derived[F[_]]: cats.Functor[F] = ${ FunctorMacros.deriveFunctorImpl[F] }
```

For algebras `Alg[_[_]]` use `Type.CtorK1.of[Alg]` (Scala 2 reads `c.WeakTypeTag[Alg[Option]]`).

Since Hearth 0.4.8 the bundles and this glue can optionally be generated from the shared file with `@CrossMacroBundle`/`@CrossMacro` (the hand-written adapters above keep working) (see `hearth-getting-started`): take the Ctor **implicitly** in the shared method (`def deriveFunctor[F[_]](implicit FCtor: Type.Ctor1[F])`) and write `@CrossMacro def derived[F[_]]: cats.Functor[F] = CrossMacroBundle[FunctorMacros](_.deriveFunctor[F])`. The generated code provides `Type.Ctor1`/`Type.Ctor2`/`Type.CtorK1` for `F[_]`/`F[_, _]`/`Alg[_[_]]` type parameters (built with `fromUntyped`, so not alias-aware: keep a hand-written adapter if you need alias handling via `c.macroApplication`; on Scala 3 only for the entry point's own type parameters).

## Classify fields with two probes

```scala
val ccInt    = CaseClass.parse(using FCtor[Int])     // F[Int]
val ccString = CaseClass.parse(using FCtor[String])  // F[String]
// zip the fields by name and compare their types:
//   Int    / String  -> DIRECT   (field: A)         map it
//   same   / same    -> INVARIANT (label: String)   copy
//   differs otherwise -> NESTED  (items: List[A])   recurse or summon TC[G]
```

## Summoning `TC[G]` for a nested constructor

No platform-specific code needed (since Hearth 0.4.0):

```scala
Type.decompose1(using fieldType) match {           // List[Int] -> (Ctor1 of List, Int)
  case Some((gCtor, _)) =>
    implicit val tcOfG: Type[cats.Functor[AnyK1]] = Type.CtorK1.of[cats.Functor].apply(using gCtor)
    Expr.summonImplicit[cats.Functor[AnyK1]].toOption // finds the real Functor[List]
  case None => None
}
```

`AnyK1`/`AnyK2` are static labels; the underlying type is the real `G`. `decompose2` splits `G[X, Y]`; types are dealiased first.

Using `G` in generated code: since Hearth 0.4.8, with the constructor implicit (`implicit val G: Type.Ctor1[AnyK1] = gCtor`), `AnyK1` inside `Expr.quote` and `Type.of` stands for the real `G` (`val xs: List[AnyK1[X]] = Nil` generates `List[List[Int]]`), and an `Expr[MyTC[AnyK1]]` can be spliced and used directly - also when the constructor is a local of a lambda (`Type.decompose2[A].map { case (ctor, _) => implicit val F: Type.Ctor2[AnyK2] = ctor; ... }`). On 0.4.7 and older pass the constructor to a helper with its own type parameter (`def body[F[_]](implicit F: Type.Ctor1[F]): Expr[...]`, called as `body[AnyK1](using gCtor)`) or splice the instance through a supertype that does not mention the label.

## Kinds Hearth does not ship (`Alg[_[_], _]`, `Res[_, _[_]]`, `HK[_[_, _]]`, ...)

Since Hearth 0.4.8 define your own type constructor in shared code, by hand - no annotation, compiler flag or generated code is needed (`@GenerateCtor`, below, is an optional shortcut):

```scala
trait CtorK2[HKT[_[_], _]] extends Type.Ctor {      // the constructor must be the LAST type parameter
  final def apply[F[_], A](implicit F: Type.Ctor1[F], A: Type[A]): Type[HKT[F, A]] =
    Type.Ctor.applyTypeArgs[HKT[F, A]](this)(F.asUntyped, UntypedType.fromTyped[A])
  final def unapply[X](X: Type[X]): Option[(Type.Ctor1[AnyK1], ??)] =
    Type.Ctor.unapplyTypeArgs(this, X).map(args =>
      (Type.Ctor1.fromUntyped[AnyK1](args(0)), UntypedType.toTyped[Any](args(1)).as_??))
}
object CtorK2 {
  def of[HKT[_[_], _]](implicit HKT: Type.Ctor.Of[CtorK2[HKT]]): CtorK2[HKT] = fromUntyped[HKT](HKT.asUntyped)
  def fromUntyped[HKT[_[_], _]](untyped: UntypedType): CtorK2[HKT] = new CtorK2[HKT] { val asUntyped: UntypedType = untyped }
}
// CtorK2.of[Alg].apply[Option, Int]; CtorK2.of[Alg].unapply(Type.of[Alg[List, String]]);
// def derive[G[_[_], _]](implicit G: CtorK2[G]) = Expr.quote(Option.empty[G[Option, Int]]) // G woven in
```

- `applyTypeArgs`/`unapplyTypeArgs` work for any kind (subtypes, aliases/lambdas reordering or fixing parameters, `None` for ignored ones). A wrong number, kind or bounds of arguments fails the expansion with `Type.Ctor.applyTypeArgs: ... takes 2 type argument(s), but 1 were given` / `... should take 1 type parameter(s), but it takes 0` / `the type argument 1 of ... (java.lang.String) is not within its bounds: >: scala.Nothing <: scala.AnyVal`; `unapplyTypeArgs` returns `None` when a read argument is outside the bounds.
- `Type.Ctor.Of[C]` is materialized where summoned (Scala 2 macro, Scala 3 plugin - both Cross-Quotes modes). Mistakes are compile errors in the macro library: `C does not extend Type.Ctor, so it is not a type constructor evidence`; `the last type argument of ... (Int) is not a type constructor ...`; for a type parameter without an evidence in scope `` `G` is a type parameter of `m`, so the type constructor it stands for is unknown here ``.
- **`@hearth.GenerateCtor`** (optional shortcut): annotate the trait, declare only the signatures (`def apply[F[_], A](implicit F: Type.Ctor1[F], A: Type[A]): Type[HKT[F, A]]`, `def unapply[X](X: Type[X]): Option[(Type.Ctor1[AnyK1], ??)]`) and it writes exactly the bodies above plus the companion's `of`/`fromUntyped`. Needs `-Ymacro-annotations` on Scala 2 and the cross-quotes plugin on Scala 3, only in the module declaring the trait (hand-written constructors need neither). Misuse errors are the same on both versions: `@GenerateCtor: can only annotate a trait, and Foo is a class`, `... has to extend Type.Ctor`, `... has abstract members that cannot be generated: ...`, `the companion of X already defines of, which @GenerateCtor generates`, `@GenerateCtor needs the -Ymacro-annotations compiler option on Scala 2 ...` / `... needs the hearth-cross-quotes compiler plugin on Scala 3`.
- Which evidence a quote uses (same rule on Scala 2 and Scala 3 typed): candidates are implicit params/vals of the enclosing and outer methods, implicit members of enclosing classes/traits (Scala 2: with a written type), and imports; inner shadows outer of the same name; exactly one built-in `Type.CtorN[G]`/`Type.CtorK1[G]` wins; otherwise one candidate is used; two built-in, or two+ others -> `Cross-Quotes: several type constructor evidences of G are in implicit scope (a, b), so it is ambiguous which constructor G stands for - keep only one of them`.
- The rule and the errors are the same with `-P:hearth.cross-quotes:typed=false` on Scala 3 (user-defined evidences work in quotes in both modes). Without any evidence of `G`, Scala 3 reports `Reference to G within quotes requires a given scala.quoted.Type[G]`; Scala 2 quotes `G` by name, so the code fails only when the macro expands.

## Generating the methods

Generate the body for the method's **own type parameters** and pass `Type.of[A]` (and `Type.Ctor1.of[G]` for a `G[_]`) **at the call site** in the splice:

```scala
Expr.quote {
  def map$macro[A, B](fa: F[A], f: A => B): F[B] = Expr.splice {
    mapBody[F, A, B](FCtor, Expr.quote(fa), Expr.quote(f))(Type.of[A], Type.of[B])
  }
  FunctorFactories.functorInstance[F]((fa: F[W1], f: W1 => W2) => map$macro[W1, W2](fa, f))
}
// the helper is ordinary shared code: all types are real, no cast to Any
def mapBody[F[_], A, B](FCtor: Type.Ctor1[F], fa: Expr[F[A]], f: Expr[A => B])(implicit A: Type[A], B: Type[B]): Expr[F[B]]

// Traverse (G[_] on Scala 2 since Hearth 0.4.7, for unbounded G taking 1 or 2 type arguments):
def traverse$macro[G[_], A, B](fa: F[A], f: A => G[B], G: Applicative[G]): G[F[B]] = Expr.splice {
  traverseBody[F, G, A, B](FCtor, Type.Ctor1.of[G], Expr.quote(fa), Expr.quote(f), Expr.quote(G))(Type.of[A], Type.of[B])
}
```

To find what to do with a field, compare its type in `F[A]` with the same field in `F[B]`: equal -> copy, `A`/`B` -> `f(x)`, `G[X]`/`G[Y]` -> summon `TC[G]` and recurse. Look the `TC[G]` instances up **before** the quote (with marker types in place of `A`, `B`) and bind them to vals around the instance: `A` and `B` do not exist there.

**Do not build the body for `F[Any]` or marker types.** Scala 2 rejects `case x: IntOnly` (`case class IntOnly(n: Int) extends F[Int]`) for a value of `F[Any]` or `F[W1]` ("pattern type is incompatible with expected type"), and accepts it for `F[A]`. Use erasure only for a shape that cannot be typed, at its boundary.

The factory is optional. It exists so that there is one class in the runtime library instead of an anonymous class per derived type; the local `def` is compiled to a method:

```scala
// runtime (MiMa-checked) code:
object FunctorFactories {
  sealed trait W1; sealed trait W2    // never instantiated, only labels
  def functorInstance[F[_]](mapFn: (F[W1], W1 => W2) => F[W2]): cats.Functor[F] = new cats.Functor[F] {
    def map[A, B](fa: F[A])(f: A => B): F[B] = mapFn.asInstanceOf[(F[A], A => B) => F[B]](fa, f)
  }
}
```

Use `W1`/`W2` only as **type arguments** (`F[W1]`, `W1 => W2`), never as a direct lambda parameter type (Scala 3 emits a `checkcast` to `W1` -> `ClassCastException`) - use `Any` for raw values in the factory's signature.

Recursion (`F[A]` in a field of `F[A]`): call the derived instance through a local `var self: TC[F]`. A quote inside a splice cannot refer to a local method with type parameters (Scala 3 compiler: "unresolved symbols: type A"). Keep the instance serializable: on Scala 2 a local method and a lambda calling each other capture the enclosing class.

When rebuilding a case class with transformed fields, keep each field's own type (`.asInstanceOf[Field]` inside a helper with `Field: Type`): constructor arguments are type-checked (see `hearth-case-classes-and-enums`). Composed type classes (Applicative = pure + map + ap, Alternative = Applicative + SemigroupK) are cheapest when each method body is derived directly (several cached defs, `hearth-def-caching`) rather than delegating to derived parent instances at runtime.

## Gotchas

- **Scala 2 `free type variable A`** -> a type of a local type param ended up in the result without going through the helper's `Type[A]` -> pass `Type.of[A]` at the call site in the splice and use that `Type[A]` in the helper.
- **Scala 2 `G does not take type parameters`**, or `Type.Ctor1.of[G]: G is a type parameter of ...` for a `G[_]` of a method inside of `Expr.quote` -> needs Hearth 0.4.7 (and a `G` without bounds).
- **Scala 2 `not found: type F`** in generated lambdas -> no implicit `Type.Ctor1[F]` in scope where the quote is written. Before Hearth 0.4.7 an `implicit val F: Type.Ctor1[F]` of an outer method was not found from a quote in a nested one: make it a parameter, or upgrade.
- **`ClassCastException ... W1`** (Scala 3) -> witness type used as a direct lambda parameter type -> use `Any` there.
- **`.asInstanceOf` is not fully erased**: the outer class is checked at runtime (`validated.asInstanceOf[Either[E, A]]` throws), only type arguments are erased.
- **`Applicative[Any]` kind mismatch on Scala 3** -> in the factory's signature use `type AnyF[X] = Any`.
- **`Type.Ctor1.of[F]: F is a type parameter of ..., so the type constructor it stands for is unknown here`** (Scala 2) -> the bundle method lacks `implicit ft: c.WeakTypeTag[F[Any]]`.
- **Kind-projector / type lambdas** (`Either[String, *]`) as `F`: supported by `Type.Ctor1.of` since Hearth 0.4.8 (before, `unapply` returned `None` on Scala 2) -> on older versions build them with `Type.Ctor2.of[Either].setA[String]`.
- **Building `[F[_]] =>> T[F]` from a type** (e.g. to summon `FunctorK[[F[_]] =>> EitherT[F, E, A]]` for a member type): since Hearth 0.4.6 use `UntypedType.lambdaOver(body, List(Type.Ctor1.of[Marker].asUntyped))` - apply the type to a marker constructor, then abstract over the marker (a proper type marker gives a `*` parameter). Returns `Either[String, UntypedType]`; get a typed constructor with `Type.CtorK1/Ctor1/CtorN.fromUntyped`, and use `applyTypeArgs` to put it in a type class. Do not hand-write `TypeLambda`/`polyType` per Scala version. Lambdas now print `[F[_]] =>> Body` on both versions.
  The exception is a lambda or alias the user passes for the macro's own type parameter (`derived[Alg[*[_], String]]`),
  which `Type.CtorK1.of[Alg]` and `Expr.quote` handle.

## Reference

- Docs: [Local type parameters in splices](https://scala-hearth.readthedocs.io/en/0.4.7/cross-quotes/#local-type-parameters-in-splices), [decomposing applied types](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#type-operations).
- Kindlings 0.4.0 (cats-derivation): [FunctorMacrosImpl](https://github.com/kubuszok/kindlings/blob/0.4.0/cats-derivation/src/main/scala/hearth/kindlings/catsderivation/internal/compiletime/FunctorMacrosImpl.scala), [ConsKMacrosImpl](https://github.com/kubuszok/kindlings/blob/0.4.0/cats-derivation/src/main/scala/hearth/kindlings/catsderivation/internal/compiletime/ConsKMacrosImpl.scala) (carry-and-absorb over direct/nested fields), [ContravariantMacrosImpl](https://github.com/kubuszok/kindlings/blob/0.4.0/cats-derivation/src/main/scala/hearth/kindlings/catsderivation/internal/compiletime/ContravariantMacrosImpl.scala), [TraverseMacrosImpl](https://github.com/kubuszok/kindlings/blob/0.4.0/cats-derivation/src/main/scala/hearth/kindlings/catsderivation/internal/compiletime/TraverseMacrosImpl.scala), witness factories [CatsDerivationFactories](https://github.com/kubuszok/kindlings/blob/0.4.0/cats-derivation/src/main/scala/hearth/kindlings/catsderivation/internal/runtime/CatsDerivationFactories.scala); Scala 2 / Scala 3 bridges in [`scala-2`](https://github.com/kubuszok/kindlings/tree/0.4.0/cats-derivation/src/main/scala-2/hearth/kindlings/catsderivation/internal/compiletime) / [`scala-3`](https://github.com/kubuszok/kindlings/tree/0.4.0/cats-derivation/src/main/scala-3/hearth/kindlings/catsderivation/internal/compiletime).
