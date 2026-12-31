# Hearth in fat JARs: what is used at runtime

Summary of the FAQ entry "Which parts of Hearth end up in my application at runtime? Can I remove the rest from a fat
JAR?". That entry was added to Hearth's docs in 0.4.6:
https://scala-hearth.readthedocs.io/en/0.4.7/faq/#which-parts-of-hearth-end-up-in-my-application-at-runtime-can-i-remove-the-rest-from-a-fat-jar
(older versioned docs do not have it). The package layout it describes is the same in 0.4.5.

Libraries built with Hearth depend on it in the normal `Compile` scope, so Hearth is on the runtime classpath and in
every fat JAR (sbt-assembly, Maven Shade, Gradle Shadow, ...). Most of it only runs inside the compiler during macro
expansion. **This only matters on the JVM**: the Scala.js and Scala Native linkers already drop unreachable code.

## Keep (used at runtime)

| Package                         | Artifact | Why                                                                          |
|---------------------------------|----------|------------------------------------------------------------------------------|
| `hearth.source`                 | `hearth` | `Line`, `File`, `FileName`, `MethodName`, `Location`, `Text` values used by your code |
| `hearth.typename`               | `hearth` | generated `TypeName[A]` instances run in your program                        |
| `hearth` (classes directly in it) | `hearth` | `HearthVersion`, `ScalaVersion`, `JDKVersion`, `LanguageVersion`, `Platform`; macros may lift them into generated code. The other classes there are compile-time only but small - keep the whole package |

## Probably only needed in tests

| Package                                         | Artifact       | Notes                                                       |
|-------------------------------------------------|----------------|-------------------------------------------------------------|
| `hearth.data`                                   | `hearth`       | `Data`, `DiffEntry`; drop only if production code never uses `Data` (since 0.4.8 `Data` no longer needs `hearth-micro-fp` at runtime) |
| `hearth` (`Suite`, `MacroSuite`, `ScalaCheckSuite`) | `hearth-munit` | must be a `% Test` dependency; if it is in the fat JAR, fix the scope instead of filtering |

## Safe to remove (macro expansion only)

| Package / dependency                                   | Artifact                            | Notes |
|--------------------------------------------------------|-------------------------------------|-------|
| `hearth.typed`, `hearth.untyped`                       | `hearth`                            | core macro API, the largest part |
| `hearth.std`, `hearth.std.extensions`, `META-INF/services/hearth.*` | `hearth`               | standard extensions, loaded by the compiler via `ServiceLoader` |
| `hearth.debug`                                         | `hearth`                            | `Debug.*` expands to the wrapped expression |
| `hearth.internal`                                      | `hearth`                            | macro implementations behind `Line`/`File`/`TypeName`/versions (0.4.8+; earlier they sat inside the runtime packages) |
| `hearth.fp`                                            | `hearth-micro-fp` (whole artifact)  | unless your production code uses micro-FP (not recommended) |
| `hearth.treeprinter`                                   | `hearth-better-printers` (whole)    | |
| `hearth.cq`                                            | `hearth-cross-quotes` (whole)       | library dependency on Scala 2; compiler plugin (never on the runtime classpath) on Scala 3 |
| `scala-compiler` (with `jline`, `java-diff-utils`)     | Scala 2.13 only, `provided` scope in Hearth's POMs | since Hearth 0.4.7 it is no longer a transitive dependency, so it will not be on your classpath unless something else pulls it in (e.g. you run the Scala compiler or the REPL) |
| `scala-reflect`                                        | Scala 2.13 only, `provided` scope in Hearth's POMs | Hearth's runtime classes do not need it; other libraries using Scala 2 runtime reflection do |

Libraries built on Hearth have the same split (their macro implementations are compile-time only); check their docs.

**Scala 3 multi-stage programming** (`scala.quoted.staging`) runs the compiler inside the application, so the
"compile-time only" packages become runtime dependencies. Untested by Hearth - keep everything if you use staging.

## sbt-assembly example (sbt 1.x, sbt-assembly 2.x)

```scala
assembly / assemblyExcludedJars := {
  val compileTimeOnlyJars = Seq(
    "hearth-better-printers_",
    "hearth-cross-quotes_",
    "hearth-micro-fp_"
    // Scala 2.13 only - not transitive dependencies of Hearth since 0.4.7 (`provided` scope in its POMs),
    // but still present if something else in your build pulls in the compiler (e.g. the REPL)
    // "scala-compiler-",
    // "jline-",
    // "java-diff-utils-"
  )
  (assembly / fullClasspath).value.filter { jar =>
    compileTimeOnlyJars.exists(jar.data.getName.startsWith)
  }
}

assembly / assemblyMergeStrategy := {
  case PathList("hearth", "typed" | "untyped" | "std" | "debug" | "internal", _*) => MergeStrategy.discard
  case PathList("META-INF", "services", service) if service.startsWith("hearth.") => MergeStrategy.discard
  // uncomment if nothing in your production code uses hearth.data.Data:
  // case PathList("hearth", "data", _*) => MergeStrategy.discard
  case other =>
    val defaultStrategy = (assembly / assemblyMergeStrategy).value
    defaultStrategy(other)
}
```

Then run the application (or its integration tests) from the fat JAR. `NoClassDefFoundError` mentioning
`hearth/...` means something needs that package at runtime: put it back (and report the class to Hearth).
