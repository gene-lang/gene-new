import gene/[types, compiler, vm, printer]
import std/unittest

# Answers for call shapes that a change to how functions are entered must keep:
# recursion, nested calls of zero to three arguments, typed parameters, errors
# raised in a callee, a fexpr that reads its non-leaf caller's locals through
# caller_env (the case a scope-register change breaks first), tail calls, names resolved through module bindings,
# rebinding, closures in the caller. Each expected value is what main prints;
# the cases are not about speed. Written ahead of the non-leaf scopeless call
# work (tmp/performance-claude.md item 6), which runs bodies with their defining
# scope as the scope register and so must leave every one of these unchanged.

const cases = [
    ("recursion", "(fn fib [n] (if (< n 2) n else (+ (fib (- n 1)) (fib (- n 2))))) (fib 15)",
     "610"),
    ("gcd", "(fn gcd [a b] (if (== b 0) a else (gcd b (// a b)))) [(gcd 48 18) (gcd 17 5) (gcd 0 9)]",
     "[6 1 9]"),
    ("mutual", "(fn ev [n] (if (== n 0) true else (od (- n 1)))) (fn od [n] (if (== n 0) false else (ev (- n 1)))) [(ev 10) (od 7) (ev 7)]",
     "[true true false]"),
    ("nested_args", "(fn a0 [] 1) (fn a1 [x] (+ x 1)) (fn a2 [x y] (+ x y)) (fn a3 [x y z] (+ x (+ y z))) (fn top [n] (+ (a3 n (a2 n (a1 n)) (a0)) (a1 (a0)))) [(top 3) (top 10)]",
     "[13 34]"),
    ("typed", "(fn t1 [x : Int] : Int (+ x 1)) (fn t2 [a : Int b : Int] : Int (+ (t1 a) b)) (fn top [n : Int] : Int (t2 (t1 n) (t1 (t1 n)))) [(top 2) (top -5)]",
     "[8 -6]"),
    ("typed_mismatch", "(fn t1 [x : Int] : Int (+ x 1)) (fn top [n] (t1 (+ n 0.5))) (try (top 1) catch TypeFault \"type fault\")",
     "\"type fault\""),
    ("module_names", "(var base 100) (fn plus [x] (+ x base)) (fn top [n] (plus (plus n))) [(top 1) (do (set base 5) (top 1))]",
     "[201 11]"),
    ("closure_in_caller", "(fn add [x] (+ x 1)) (fn top [n] (let f (fn [y] (add y))) (f (add n))) (top 4)",
     "6"),
    ("callee_error", "(fn boom [x] (fail (Error ^_msg \"boom\"))) (fn mid [x] (+ 1 (boom x))) (fn top [x] (mid x)) (try (top 1) catch Error $err/.message)",
     "\"boom\""),
    ("tail_call", "(fn count [n acc] (if (== n 0) acc else (count (- n 1) (+ acc 1)))) (count 5000 0)",
     "5000"),
    ("shadowing", "(fn f [x] (+ x 1)) (fn g [f] (+ f 10)) (fn top [x] (g (f x))) (top 1)",
     "12"),
    ("returns_value_kinds", "(fn s [x] \"s\") (fn l [x] [x x]) (fn m [x] {^k x}) (fn top [n] [(s n) (l n) (m n)]) (top 3)",
     "[\"s\" [3 3] {^k 3}]"),
    ("fexpr_reads_caller_local",
     "(fn run_it! [form] (eval form ^in caller_env)) (fn top [n] (let k (+ n 1)) (run_it! (+ k 10))) [(top 1) (top 5)]",
     "[12 16]"),
    ("fexpr_through_a_second_call",
     "(fn run_it! [form] (eval form ^in caller_env)) (fn viaCallee [n] (let m (* n 2)) (run_it! m)) (viaCallee 4)",
     "8"),
    ("rebinding", "(fn a [x] (+ x 1)) (fn b [x] (+ x 100)) (var cur a) (fn top [n] (cur n)) [(top 1) (do (set cur b) (top 1))]",
     "[2 101]"),
]

suite "call shapes":
  for (name, source, expected) in cases:
    test name:
      check run(compileSource(source), newGlobalScope()).print() == expected
