---
name: hearth-expr-parsing-dsl
description: >-
  Hearth for non-derivation Scala 2.13 / Scala 3 macros - parsing selector lambdas and DSLs with DestructuredExpr
  (parse, MethodCall, AppliedInstance / AppliedTypes / AppliedValues, receiver, extractFieldPath, extractLambda,
  skipContextualWrappers, ValDefinition / LocalReference, findReferences, DestructuredExpr.findCalls), marker methods with @compileTimeOnly and
  invariant implicit evidence (`_.a.b.each.when[T]`, quicklens/optics-like modify), MatchCase for non-exhaustive
  matches, calling methods via the Method builder chain, AnonymousInstance for mocks / proxies (`new Trait {
  override ... }`), enclosingScope / Enclosure / enclosingMethodParameters for MacWire-like dependency injection.
  Use when building optics, query builders, mocking, DI wiring or grammar DSLs with Hearth.
license: Apache-2.0
metadata:
  library: hearth
  library-version: "0.4.7"
---

# Hearth for DSLs, optics, mocks and DI

Macros that read user code (selector lambdas, blocks) or the call site's surroundings and generate code - no rule chain or derivation cache needed.

**Version.** Written for Hearth 0.4.7. Check the version in the user's build (build.sbt / build.mill / project.scala `//> using dep`); if it differs, prefer the docs for that version: https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#destructuredexpr (replace `0.4.7`).

## Module shape

- Shared `private[mylib] trait XMacrosImpl { this: MacroCommons => def x[...](...): Expr[...] }`.
- Per-platform bridge: Scala 2 `class XMacros(val c: blackbox.Context) extends MacroCommonsScala2 with XMacrosImpl`; Scala 3 `class XMacros(q: Quotes) extends MacroCommonsScala3(using q), XMacrosImpl` + object forwarding methods.
- Per-platform syntax: Scala 2 `implicit class ... { def x(...): R = macro ... }`; Scala 3 `extension (inline obj: T) inline def x(...): R = ${ ... }`. Take selector lambdas as `inline` parameters on Scala 3 so the tree is visible.
- Errors: `Environment.reportErrorAndAbort(msg, node.position.get)` at the offending sub-expression (or collect them in `MIO` if there can be several).

## Parsing expressions: `DestructuredExpr`

```scala
DestructuredExpr.extractFieldPath[Person, String](selector) match {   // `_.address.street` only
  case Right(path) => path.fieldNames                                  // List("address", "street")
  case Left(err)   => Environment.reportErrorAndAbort(err)
}

def steps(node: DestructuredExpr): List[String] = node match {         // general walk
  case mc: DestructuredExpr.MethodCall => mc.receiver.fold(List.empty[String])(steps) :+ mc.method.name
  case _                               => Nil
}
DestructuredExpr.extractLambda(selector) match {
  case Right(info) => steps(info.body)                                 // info.params: List[Lambda.Param]
  case Left(err)   => Environment.reportErrorAndAbort(err)
}
```

- Nodes are plain classes without extractors, so match them with type patterns (`case mc: DestructuredExpr.MethodCall => mc.method / mc.applied / mc.receiver`): `MethodCall` (`method: Method`, `applied: List[MethodCall.Applied]`) where `Applied` is `AppliedInstance` (`.value`), `AppliedTypes` (`.typeArgs: List[??]`), `AppliedValues` (`.args: List[DestructuredExpr]`); plus `Lambda`, `Lambda.ParamRef`, `Literal(value)`, `Singleton`, `Block`, `ValDefinition`, `LocalReference`, `Import`, `LocalDefinition`, `Varargs`, `NonDestructurable`. Every node has `tpe: ??`, `toUntypedExpr`, `position`, `plainPrint` (`MethodCall` prints as `p.name` / `Tuple2.apply[A, B](a, b)` / `new T(args)` since 0.4.8; before it glued the instance after the name, `namep` - do not match on that).
- `mc.receiver` normalizes `implicit class` (`Ops(x).each`), implicit conversion (`toOps(x).each`) and Scala 3 `extension` (`each(x)`) forms to `x`. On Scala 3 before Hearth 0.4.8 a conversion that the imported object inherits from a trait (`object syntax extends EachSyntax`, quicklens/difflicious style) was `NonDestructurable`, so `receiver` could not see through it; fixed in 0.4.8.
- Type patterns on nodes (`case mc: DestructuredExpr.MethodCall`) warned on Scala 2 before 0.4.8 ("The outer reference in this type test cannot be checked at run time", fatal with `-Werror`); since 0.4.8 no `@nowarn` is needed.
- Implicit evidence and `using` arguments appear as extra `AppliedValues`; on Scala 3 an `extension [C] def when[T <: C]` has **two** `AppliedTypes` clauses - take the last one's last argument.
- Context-function DSLs (`Ctx ?=> A => B`): `DestructuredExpr.skipContextualWrappers(node)` peels the contextual lambda / binding block (no-op on Scala 2).
- Block DSLs: `ValDefinition`/`LocalReference` share the same `LocalBinding` instance - compare with `eq`, never by name; `binding.isExternal` for vals defined outside the parsed block; `binding.rhs: Option[DestructuredExpr]` (since 0.4.8) is the value it was initialized with - also for external local vals and, on Scala 3, for the proxies inlining binds an `inline def`'s `this`/arguments to (`Builder_this`), so a macro called from an `inline def` follows the user's chain through `case ref: LocalReference if ref.binding.isInlineProxy => ref.binding.rhs`; `None` for parameters. Check `binding.isInlineProxy` (0.4.8, Scala 3; `false` on Scala 2) before splicing parts of an external binding's `rhs`: for a user's `val` that expression was already evaluated; `node.findReferences(bindings)` searches the whole tree; `lambda.unusedParams`. For calls of given methods anywhere in any expression (also a summoned instance, with macro-generated code), with their inferred type arguments: `DestructuredExpr.findCalls(expr, methods*)` (0.4.8) returns them as `MethodCall`s (walks the complete tree like `findReferences`, destructures each hit; `receiver` is `None` for imported methods) instead of a hand-written `TreeAccumulator`/`tree.collect`.
- Recover a precisely typed expression: `node.toUntypedExpr.asTyped[node.tpe.Underlying].as_??` (after `import node.tpe.Underlying`).
- Annotation arguments: `Annotations.parse(ann)` reads them by parameter name, defaults included (see `hearth-case-classes-and-enums`); `Annotations.constructorArguments(ann)` gives the raw tree arguments by position.

## Marker DSLs (`.each`, `.at(i)`, `.when[T]`)

Markers only make the path type-check; the macro rewrites them:

```scala
// Scala 3
extension [C, A](c: C)(using IsElementOf.Aux[C, A])
  @scala.annotation.compileTimeOnly("each can only be used inside modify")
  def each: A = sys.error("each can only be used inside modify")
```

- Pin element types with an **invariant** evidence on the exact container type (`IsElementOf[C] { type Elem }`); a bare `extension [F[_], A](fa: F[A])` lets Scala 2 widen `List[Int]` to `A = Any`. Materialize the evidence with a macro consulting `IsCollection`/`IsMap`/`IsOption` - a **whitebox** macro on Scala 2 (`val c: whitebox.Context` on the bundle, still a `MacroCommonsScala2`) and `transparent inline given` on Scala 3 - so every container with a provider gets `.each` automatically.
- Scala 2 consumes the refined evidence through an implicit **conversion** (`implicit def toEachOps[C](c: C)(implicit ev: IsElementOf[C]): EachOps[C, ev.Elem]`), not an `implicit class`.
- Give all evidences a common non-sealed marker trait so the parser can drop evidence arguments with one `<:<` check.
- `@compileTimeOnly` fires on Scala 3 extensions but not reliably on Scala 2 implicit-class methods: keep `sys.error` bodies too and do not assert the compile error cross-platform.
- Optionally confine Scala 3 markers to the DSL with a phantom context function (`Ctx ?=> (S => A)`, markers require `(using Ctx)`, `Ctx` has no public instance).

## Generating the transformation

- Copy-with-modification: `CaseClass.parse[S]`, `cc.caseFieldValuesAt(s)` for all fields, replace one, rebuild with `cc.construct[F]` or `cc.copyMethod()`; recurse into the focused field through a helper with a regular type parameter (`buildModify[F: Type](...)`) so its path-dependent type never enters a quote.
- Non-exhaustive subtype step (`.when[Sub]`): `MatchCase.matchOn(scrutinee)(NonEmptyVector(MatchCase.typeMatch[Sub]().map(...), MatchCase.typeMatch[S]().map(identity)))` - the parent-type arm is the fall-through; Scala 3 marks the scrutinee `@unchecked`.
- Collection steps: dispatch on `IsMap`/`IsCollection`/`IsOption`/`IsEither` and rebuild with `factory`/`build` (see `hearth-standard-extensions`), so any container with a provider works.
- Calling arbitrary methods/constructors: `method.fold(onInstance, onTypes, onValues)` (`Either[String, Expr_??]`) or match `Method.OnInstance` / `ApplyTypes` / `ApplyValues` / `Result[R]` and `build()`. Keep applying while the step is `ApplyValues` (implicit clauses are separate steps). Arguments are `Map[String, Expr_??]`; omitted defaulted params use their defaults.

Polymorphic lambdas (Scala 3, since Hearth 0.4.6): `[A] => (a: A) => body` parses as a `Lambda` with
`typeParams: List[Lambda.TypeParam]` (`name`, `tpe`, bounds) and `isPolymorphic`, on 3.3 (anonymous class) and 3.10+
(nested closure) alike; `TypeParam.tpe` matches the body's references and is valid only inside the lambda. A call
`f[Int](1)` / `f("a")` on a polymorphic function value is a `MethodCall(apply)` with receiver `ParamRef(f)`,
`AppliedTypes`, `AppliedValues`.
Tuples and case-class companion calls (since Hearth 0.4.6, both versions): `(a, b)`, `Tuple2(a, b)`, `Foo(a, b)` are a
`MethodCall(apply)` on the companion `Singleton` with `AppliedTypes`/`AppliedValues` (on Scala 3 before 0.4.6 they were
`NonDestructurable`). Scala 3 gotchas: tuples of more than 22 elements are `TupleXXL.apply` with one `Varargs`; `a *: t`,
`t(0)`, `t.head` and named-tuple literals are inlined `Block`s (the compiler drops the original call); on 3.10 `a -> b`
comes out the same as `(a, b)`.

## Mocks and proxies: `AnonymousInstance`

```scala
AnonymousInstance.parse[A].toEither match {        // parseWithMixins[A](mixins: List[??])
  case Right(ai) =>
    val overrides: Map[UntypedMethod, OverrideBody] = ai.mustOverride.map { cm =>
      cm.method.asUntyped -> new OverrideBody {
        def apply(octx: OverrideContext): Expr_?? = stubFor(octx) // octx.self, method, parameters, returnType, typeParameters, returnsThisType
      }
    }.toMap
    // constructorArgs: arguments for the chosen constructor's parameters, by name; Map.empty only for a no-arg/all-default one
    ai.construct(constructor = ai.classParent.flatMap(_._2.headOption), constructorArgs = Map.empty, overrides = overrides) match {
      case Right(expr)  => expr
      case Left(errors) => Environment.reportErrorAndAbort(errors.toVector.mkString("\n"))
    }
  case Left(reason) => Environment.reportErrorAndAbort(reason)  // final, sealed, inaccessible type, class parent without an
                                                               // accessible constructor, 2+ class parents (parseWithMixins)
}
```

`mustOverride`, `mayOverride`, `cannotOverride`, `diamondConflicts`, `classParent: Option[(??, List[Method])]`, `traitParents`. When `octx.returnsThisType`, return `octx.self` without casting. An abstract `var` can be implemented only on Scala 2.

Members mentioning an inner type of the parent (`trait Alg { trait Embedded; def e(): Embedded }`) work on both versions. On Scala 2 `octx.returnType` is then the projection `Alg#Embedded`, which a body can name (`x.asInstanceOf[R]`); Hearth casts the result to the member's own `this.Embedded`. On Scala 3 `octx.parameters` have the parameters' singleton types (`s.type`), which conform to the declared types. An alias of the parent (`type L[F[_]] = Alg[F, String]`, also applied to a witness constructor) is constructed through the class it stands for.

Forwarding methods with dependent types (`def m[A](f: DepFn[A])(out: f.Out): f.Out`) to a source instance with
`Method.fold` works since Hearth 0.4.6, the same on both versions: an override parameter that later types refer to
is typed `f.type`, so `fold` expects `out: f.Out` and `OverrideContext.returnType` is `f.Out` / `List[A => f.Out]`
(on Scala 2 the body's result is still cast to the override's result type). A genuine projection prints with its
prefix (`DepFn[Int]#Out` on Scala 2, `DepFn[Int].Out` on Scala 3).

Refined targets and type members (since Hearth 0.4.6): `AnonymousInstance` of `Alg[F] { type T = String }` (or an `Aux`
alias) emits the type members the refinement fixes automatically. Members left abstract are listed by
`abstractTypeMembers` and must be defined in the 4-argument `construct(constructor, args, overrides,
typeMemberDefinitions)` with `AnonymousInstance.TypeMemberDefinition.Alias(tpe)` (`type T = tpe`, no type params) or
`SameAsIn(source)` (`type T = source.T` / `type F[X] = source.F[X]`; `source` must be a stable reference - the
cats-tagless "delegate abstract types" pattern). A missing definition is a `Left`. Not supported: refinements adding
methods, refinements on mixins passed to `parseWithMixins`.

## DI: `enclosingScope`

`enclosingScope: NonEmptyVector[Enclosure]` (member of `MacroCommons`, innermost first): `Enclosure.Method` (`localValues` - **Scala 2 only**, closest method), `Enclosure.Value`, `Enclosure.Class` (`members: List[Method]`, `thisRef: Option[Expr_??]` - only for the closest class), `Enclosure.Object` (`thisRef: Expr_??`), `Enclosure.Package` (differs between versions). `Environment.enclosingMethodParameters: List[List[Enclosure.Parameter]]` (`name`, `tpe`, `ref`, `isImplicit`, `isByName`) works the same on both. Call a member: find it in `members`, apply it to `thisRef` with the `Method` chain.

On Scala 2 the macro call may sit in a `val`/`lazy val`/`def` without a type ascription (`lazy val x = wire[X]`): that
definition is being typed during the expansion, so its `Enclosure.Value.tpe` is `Any` and it is left out of the
enclosing class's `members`. On Scala 3 the same happens inside a transparent inline macro, e.g.
`val errors = compileErrors(...)`: `tpe` is `Any` (Hearth 0.4.6 and older crash there with `CyclicReference:
Recursive value errors needs type` - walk the owner chain yourself or upgrade). In a self-typed trait (`this: Provider =>`) `members` include the self-type's members
with `isDeclared = false` and the trait's own with `isDeclared = true`, on both versions.

Members wired from each other on Scala 2 (`lazy val a = wire[A]; lazy val b = wire[B]` with `B(a: A)`), since Hearth
0.4.6: reading a sibling's `knownReturning` (or calling it) makes scalac infer its type, which expands its macro - a
cycle. Check `Enclosure.Class/Object.uninferredMembers` first: each `UninferredMember` has `name`, `isBeingTyped` (it
holds this macro call - not in `members`, cannot be referenced) and `unexpandedType: Option[??]` (the right-hand side
typed with macros disabled: `A` for `wire[A]` when `def wire[T]: T = macro ...`). Decide from `unexpandedType` whether
the member is needed, and only then use it from `members`. Listing `members` no longer infers value types. Always empty
on Scala 3 (inline macros expand after member types are inferred).
Since 0.4.6 `Environment.enclosingMethodParameters` also works in a `def` without a result type on Scala 2 (read from
the tree; `Nil` for an untyped `val`/`lazy val`), and `uninferredMembers` also finds classes inside snippets
type-checked with `c.typecheck` (e.g. `compileErrors`).
Listing `members` infers nothing on Scala 2 since 0.4.6 - neither untyped values nor defs without a result type (their
parameters come from the tree; such a def's parameters report no default values until its type is inferred, e.g. by
reading `knownReturning`). `unexpandedType` also covers defs with parameters. Still completed when listed: generic
untyped defs and defs whose parameter types depend on other parameters.

## Gotchas

- **`class type required but M found` / `M is not a class type`** from `classOf[M]` for an abstract macro type param -> summon `ClassTag[M]` during expansion and use `Expr.quote(Expr.splice(ct).runtimeClass)`.
- **`found ...this.Class[_], required Class[_]`** -> inside `MacroCommons`, `Class` is Hearth's `Class[A]` view; write `java.lang.Class` (and prefer `java.lang.Class[Any]` over `[?]` in quotes).
- **Element type widened to `Any` on Scala 2** -> covariant marker signature; use invariant evidence.
- **`<non-destructurable: $anonfun>` / lambda not recognized** -> context-function or `Inlined` wrappers left in place; use `skipContextualWrappers` / `extractLambda`; on Scala 3 make the parameter `inline`.
- **Test-only trap (Scala 3)**: a `B ?=> C` value is eta-applied wherever a given is in scope, even when passed as `Any`; store it as `B => C` if you need the function itself.
- **DI sees nothing on Scala 3** -> `localValues` is always empty there; rely on class/object members and `enclosingMethodParameters`.
- **Scala 2 lambdalift crash `Could not find proxy for val foo`** after splicing a part of a parsed lambda outside of it (e.g. the predicate of `_.xs.eachWhere(_.name == foo)` bound to a `val` or spliced into a quote) -> the part's own definitions are owned by the parsed lambda. Fixed in Hearth 0.4.8 (such parts are retyped where they are spliced, at the top level of `Expr.quote` and in `ValDefs.createVal`/`createVar`); with 0.4.7 and older call `c.internal.changeOwner(lambdaBody, lambda.symbol, c.internal.enclosingOwner)` on Scala 2 before using the parts. On 0.4.8 drop that workaround. Parts that use the lambda's parameters cannot be moved out at all.

## Reference

- Docs: [DestructuredExpr](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#destructuredexpr), [Method](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#method), [MatchCase](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#matchcase), [AnonymousInstance](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#anonymousinstancea), [Enclosing scope](https://scala-hearth.readthedocs.io/en/0.4.7/basic-utilities/#enclosing-scope).
- Kindlings 0.4.0: optics [ModifyMacrosImpl](https://github.com/kubuszok/kindlings/blob/0.4.0/optics/src/main/scala/hearth/kindlings/optics/internal/compiletime/ModifyMacrosImpl.scala) (+ [per-platform markers](https://github.com/kubuszok/kindlings/tree/0.4.0/optics/src/main)), mocks [MockMacrosImpl](https://github.com/kubuszok/kindlings/blob/0.4.0/mock/src/main/scala/hearth/kindlings/mock/internal/compiletime/MockMacrosImpl.scala), DI [WiringMacrosImpl](https://github.com/kubuszok/kindlings/blob/0.4.0/di/src/main/scala/hearth/kindlings/di/internal/compiletime/WiringMacrosImpl.scala), [parser](https://github.com/kubuszok/kindlings/tree/0.4.0/parser) (block DSL).
