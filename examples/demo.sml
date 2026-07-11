(* demo.sml - generate v4/v7/v5 UUIDs from literal seeds (no unseeded RNG, no
   system clock), and exercise parsing/equality. Deterministic: identical
   output on every run and both compilers. *)

structure U = Uuid

(* A tiny deterministic LCG byte source seeded from a literal constant --
   good enough to demonstrate the caller-supplied-randomness API without
   pulling in an external RNG or reading real entropy. *)
fun mkByteSource (seed : Word32.word) =
  let
    val state = ref seed
  in
    fn () =>
      let
        val s = Word32.+ (Word32.* (!state, 0w1103515245), 0w12345)
        val () = state := s
      in
        Word8.fromInt (Word32.toInt (Word32.andb (Word32.>> (s, 0w16), 0wxFF)))
      end
  end

val () = print "=== sml-uuid demo ===\n\n"

val () = print "-- v4 (random, deterministic seeded source) --\n"
val id4 = U.v4 (mkByteSource 0wx12345678)
val () = print ("  " ^ U.toString id4 ^ "  (version " ^ Int.toString (U.version id4) ^ ")\n")

val () = print "\n-- v7 (time-ordered: fixed millis + seeded random tail) --\n"
val id7a = U.v7 {millis = 1700000000000, randByte = mkByteSource 0wxCAFEBABE}
val id7b = U.v7 {millis = 1700000000001, randByte = mkByteSource 0wxCAFEBABE}
val () = print ("  " ^ U.toString id7a ^ "\n")
val () = print ("  " ^ U.toString id7b ^ "\n")
val () = print ("  lexicographically monotonic = "
                ^ Bool.toString (U.toString id7a < U.toString id7b) ^ "\n")

val () = print "\n-- v5 (name-based, deterministic SHA-1 hash) --\n"
val id5a = U.v5 {namespace = U.namespaceDns, name = "example.com"}
val id5b = U.v5 {namespace = U.namespaceDns, name = "example.com"}
val () = print ("  v5 dns example.com = " ^ U.toString id5a ^ "\n")
val () = print ("  repeatable          = " ^ Bool.toString (U.equals (id5a, id5b)) ^ "\n")

val () = print "\n-- parse round-trip --\n"
val s = U.toString id5a
val () = print ("  fromString (toString id5a) roundtrips = "
                ^ (case U.fromString s of
                       SOME u => Bool.toString (U.equals (u, id5a))
                     | NONE => "PARSE FAILED")
                ^ "\n")
val () = print ("  fromString \"not-a-uuid\" = "
                ^ (case U.fromString "not-a-uuid" of SOME _ => "SOME" | NONE => "NONE")
                ^ "\n")

val () = print "\n-- nil UUID --\n"
val () = print ("  " ^ U.toString U.nil_ ^ "  (version " ^ Int.toString (U.version U.nil_) ^ ")\n")
