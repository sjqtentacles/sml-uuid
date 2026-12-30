(* Test suite for the Uuid structure, standardized on the shared
 * sml-test Harness. *)

structure Tests =
struct
  open Harness

  structure U = Uuid

  (* a deterministic byte source: 0,1,2,...,255,0,1,... *)
  fun counter () =
      let val r = ref 0
      in fn () => let val v = !r in r := (v + 1) mod 256; Word8.fromInt v end end

  (* a constant byte source *)
  fun constByte b () = Word8.fromInt b

  fun run () =
    let
    (* ---- nil ---- *)
    val () = check "nil toString" (U.toString U.nil_ = "00000000-0000-0000-0000-000000000000")
    val () = check "nil bytes length 16" (Word8Vector.length (U.bytes U.nil_) = 16)
    val () = check "nil version 0" (U.version U.nil_ = 0)
    val () = check "nil equals nil" (U.equals (U.nil_, U.nil_))

    (* ---- v4 with deterministic source (bytes 0..15) ---- *)
    val u4 = U.v4 (counter ())
    val () = check "v4 known string"
                   (U.toString u4 = "00010203-0405-4607-8809-0a0b0c0d0e0f")
    val () = check "v4 version is 4" (U.version u4 = 4)
    val () = check "v4 bytes length 16" (Word8Vector.length (U.bytes u4) = 16)
    (* variant nibble: first char of 4th group must be in {8,9,a,b} *)
    val () =
      let val s = U.toString u4
          val variantChar = String.sub (s, 19)
      in check "v4 variant nibble in {8,9,a,b}"
               (variantChar = #"8" orelse variantChar = #"9"
                orelse variantChar = #"a" orelse variantChar = #"b")
      end

    (* v4 with all-0xFF source: version/variant bits still correct *)
    val uff = U.v4 (constByte 255)
    val () = check "v4 all-FF version 4" (U.version uff = 4)
    val () =
      let val variantChar = String.sub (U.toString uff, 19)
      in check "v4 all-FF variant nibble valid"
               (variantChar = #"8" orelse variantChar = #"9"
                orelse variantChar = #"a" orelse variantChar = #"b")
      end

    (* ---- v7 timestamp prefix ---- *)
    (* millis = 0x0123456789AB -> first 6 bytes big-endian *)
    val ts : IntInf.int = 0x0123456789AB
    val u7 = U.v7 {millis = ts, randByte = constByte 0}
    val () = check "v7 version is 7" (U.version u7 = 7)
    val () = check "v7 timestamp prefix big-endian"
                   (String.isPrefix "0123456789ab" (String.translate
                      (fn #"-" => "" | c => String.str c) (U.toString u7)))
    val () =
      let val b = U.bytes u7
          fun bv i = Word8.toInt (Word8Vector.sub (b, i))
      in check "v7 prefix bytes"
               (bv 0 = 0x01 andalso bv 1 = 0x23 andalso bv 2 = 0x45
                andalso bv 3 = 0x67 andalso bv 4 = 0x89 andalso bv 5 = 0xAB)
      end

    (* v7 monotonic across increasing millis (compare string lexicographically) *)
    val () =
      let
        val a = U.toString (U.v7 {millis = 1000, randByte = constByte 0})
        val b = U.toString (U.v7 {millis = 2000, randByte = constByte 0})
        val c = U.toString (U.v7 {millis = 1000000, randByte = constByte 0})
      in
        check "v7 monotonic by timestamp" (a < b andalso b < c)
      end

    (* v7 timestamp range: 48 bits unsigned, anything else raises Domain *)
    fun v7str m = U.toString (U.v7 {millis = m, randByte = constByte 0})
    fun v7domain m = (ignore (v7str m); false) handle Domain => true
    val () = check "v7 millis = 0"
                   (v7str 0 = "00000000-0000-7000-8000-000000000000")
    val () = check "v7 millis = 2^48-1"
                   (v7str 281474976710655 = "ffffffff-ffff-7000-8000-000000000000")
    val () = check "v7 millis = 2^48 raises Domain" (v7domain 281474976710656)
    val () = check "v7 millis = ~1 raises Domain" (v7domain (~1))

    (* ---- toString / fromString round-trip ---- *)
    val () = check "fromString of v4 round-trips"
                   (case U.fromString (U.toString u4) of
                        SOME u => U.equals (u, u4) | NONE => false)
    val () = check "fromString accepts uppercase"
                   (case U.fromString "00010203-0405-4607-8809-0A0B0C0D0E0F" of
                        SOME u => U.equals (u, u4) | NONE => false)
    val () = check "fromString nil round-trips"
                   (case U.fromString "00000000-0000-0000-0000-000000000000" of
                        SOME u => U.equals (u, U.nil_) | NONE => false)
    val () = check "toString of fromString is identity (lowercase)"
                   (case U.fromString "12345678-9abc-def0-1234-567890abcdef" of
                        SOME u => U.toString u = "12345678-9abc-def0-1234-567890abcdef"
                      | NONE => false)

    (* ---- fromString rejects malformed ---- *)
    fun rejects s = not (Option.isSome (U.fromString s))
    val () = check "reject empty" (rejects "")
    val () = check "reject too short" (rejects "1234")
    val () = check "reject missing hyphens"
                   (rejects "000102030405460788090a0b0c0d0e0f")
    val () = check "reject wrong hyphen position"
                   (rejects "0001020-30405-4607-8809-0a0b0c0d0e0f")
    val () = check "reject non-hex char"
                   (rejects "0001020g-0405-4607-8809-0a0b0c0d0e0f")
    val () = check "reject too long"
                   (rejects "00010203-0405-4607-8809-0a0b0c0d0e0fff")
    val () = check "reject extra hyphen group"
                   (rejects "0001-0203-0405-4607-8809-0a0b0c0d0e0f")

    (* ---- v5 (name-based, SHA-1) ---- *)
    (* standard RFC 4122 namespace UUIDs *)
    val () = check "namespaceDns string"
                   (U.toString U.namespaceDns = "6ba7b810-9dad-11d1-80b4-00c04fd430c8")
    val () = check "namespaceUrl string"
                   (U.toString U.namespaceUrl = "6ba7b811-9dad-11d1-80b4-00c04fd430c8")
    val () = check "namespaceOid string"
                   (U.toString U.namespaceOid = "6ba7b812-9dad-11d1-80b4-00c04fd430c8")
    val () = check "namespaceX500 string"
                   (U.toString U.namespaceX500 = "6ba7b814-9dad-11d1-80b4-00c04fd430c8")

    (* known RFC 4122 v5 vectors *)
    val v5dns1 = U.v5 {namespace = U.namespaceDns, name = "example.com"}
    val () = check "v5 dns example.com"
                   (U.toString v5dns1 = "cfbff0d1-9375-5685-968c-48ce8b15ae17")
    val v5dns2 = U.v5 {namespace = U.namespaceDns, name = "python.org"}
    val () = check "v5 dns python.org"
                   (U.toString v5dns2 = "886313e1-3b8a-5372-9b90-0c9aee199e5d")
    val v5url = U.v5 {namespace = U.namespaceUrl, name = "http://example.com/"}
    val () = check "v5 url http://example.com/"
                   (U.toString v5url = "0a300ee9-f9e4-5697-a51a-efc7fafaba67")

    (* version nibble and variant bits *)
    val () = check "v5 version is 5" (U.version v5dns1 = 5)
    val () = check "v5 bytes length 16" (Word8Vector.length (U.bytes v5dns1) = 16)
    val () =
      let val variantChar = String.sub (U.toString v5dns1, 19)
      in check "v5 variant nibble in {8,9,a,b}"
               (variantChar = #"8" orelse variantChar = #"9"
                orelse variantChar = #"a" orelse variantChar = #"b")
      end
    val () =
      let val b8 = Word8Vector.sub (U.bytes v5dns1, 8)
      in check "v5 variant bits 10xxxxxx"
               (Word8.andb (b8, 0wxC0) = 0wx80)
      end

    (* deterministic: same inputs -> same output *)
    val () = check "v5 deterministic"
                   (U.equals (v5dns1, U.v5 {namespace = U.namespaceDns, name = "example.com"}))
    (* different name -> different uuid *)
    val () = check "v5 distinct names differ" (not (U.equals (v5dns1, v5dns2)))

    (* toString / fromString round-trip for v5 *)
    val () = check "v5 fromString round-trips"
                   (case U.fromString (U.toString v5dns1) of
                        SOME u => U.equals (u, v5dns1) | NONE => false)

    (* ---- equals discriminates ---- *)
    val () = check "different uuids not equal" (not (U.equals (u4, U.nil_)))
    val () = check "v4 differs from all-FF v4" (not (U.equals (u4, uff)))

    (* ---- sml-check properties ---- *)
    val () = section "sml-check properties"

    (* A byte source built from a generated 16-byte list, cycling if ever
       asked for more (v4 only ever pulls exactly 16). Pure and reproducible:
       the same generated list always yields the same source. *)
    fun mkByteSource (ws : Word8.word list) : unit -> Word8.word =
      let
        val arr = Array.fromList ws
        val n = Array.length arr
        val idx = ref 0
      in
        fn () => let val v = Array.sub (arr, !idx mod n)
                 in idx := !idx + 1; v end
      end

    val genByte = Check.map Word8.fromInt (Check.choose (0, 255))
    val genBytes16 = Check.listOfLen 16 genByte
    val genV4 = Check.map (fn ws => U.v4 (mkByteSource ws)) genBytes16

    (* A safe printable-ASCII name generator for v5 (name-based, deterministic
       from namespace + name -- no system randomness involved). *)
    val genName = Check.stringOf (Check.charRange (Char.chr 32, Char.chr 126))

    (* prop: parse (toString u) round-trips to an equal uuid. *)
    val () =
      Harness.check "prop: fromString (toString u) = SOME u"
        (case Check.quickCheck
                (Check.forAll genV4 U.toString
                   (fn u => case U.fromString (U.toString u) of
                                SOME u' => U.equals (u, u')
                              | NONE => false)) of
             Check.Passed _ => true
           | Check.Failed _ => false)

    (* prop: toString always produces the canonical 8-4-4-4-12 shape: 36
       characters with hyphens at positions 8, 13, 18, 23. *)
    val () =
      Harness.check "prop: toString has 36 chars with hyphens at 8/13/18/23"
        (case Check.quickCheck
                (Check.forAll genV4 U.toString
                   (fn u =>
                      let val s = U.toString u
                      in
                        String.size s = 36
                        andalso String.sub (s, 8) = #"-"
                        andalso String.sub (s, 13) = #"-"
                        andalso String.sub (s, 18) = #"-"
                        andalso String.sub (s, 23) = #"-"
                      end)) of
             Check.Passed _ => true
           | Check.Failed _ => false)

    (* prop: v5 is a pure function of (namespace, name) -- the same name
       always produces an equal uuid. *)
    val () =
      Harness.check "prop: v5 is deterministic in (namespace, name)"
        (case Check.quickCheck
                (Check.forAll genName (fn s => s)
                   (fn name =>
                      U.equals (U.v5 {namespace = U.namespaceDns, name = name},
                                U.v5 {namespace = U.namespaceDns, name = name}))) of
             Check.Passed _ => true
           | Check.Failed _ => false)

    (* prop: distinct names (same namespace) produce distinct v5 uuids. *)
    val () =
      Harness.check "prop: v5 distinct names yield distinct uuids"
        (case Check.quickCheck
                (Check.forAll
                   (Check.filter (fn (a, b) => a <> b) (Check.tuple2 (genName, genName)))
                   (fn (a, b) => a ^ " vs " ^ b)
                   (fn (a, b) =>
                      not (U.equals (U.v5 {namespace = U.namespaceDns, name = a},
                                     U.v5 {namespace = U.namespaceDns, name = b})))) of
             Check.Passed _ => true
           | Check.Failed _ => false)
  in
    Harness.run ()
  end
end
