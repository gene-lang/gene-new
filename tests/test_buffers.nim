import gene/[types, compiler, vm, printer]
import std/unittest

proc evalBuffer(source: string): Value =
  run(compileSource(source), newGlobalScope())

suite "packed numeric buffers":
  test "fixed-width element types use their declared storage width":
    for (name, width, storage) in [
        ("I8", 1, bskI8), ("U8", 1, bskU8),
        ("I16", 2, bskI16), ("U16", 2, bskU16),
        ("I32", 4, bskI32), ("U32", 4, bskU32),
        ("I64", 8, bskI64), ("U64", 8, bskU64),
        ("F32", 4, bskF32), ("F64", 8, bskF64)]:
      let buffer = evalBuffer("($buffer " & name & " 1024)")
      check buffer.bufferStorageKind == storage
      check buffer.bufferLen == 1024
      check buffer.bufferStorageBytes == 1024 * width
      check buffer.bufferItem(1023).print() ==
        (if storage in {bskF32, bskF64}: "0.0" else: "0")

  test "signed and unsigned extrema survive storage without truncation":
    for (name, values) in [
        ("I8", "[-128 127]"), ("U8", "[0 255]"),
        ("I16", "[-32768 32767]"), ("U16", "[0 65535]"),
        ("I32", "[-2147483648 2147483647]"),
        ("U32", "[0 4294967295]"),
        ("I64", "[-9223372036854775808 9223372036854775807]"),
        ("U64", "[0 18446744073709551615]")]:
      check evalBuffer("(($buffer " & name & " " & values &
                       ") .to_list)").print() == values

  test "F32 rounds storage while F64 retains its precision":
    let single = evalBuffer("($buffer F32 [0.1 -0.0])")
    check single.bufferItem(0).floatVal == 0.10000000149011612
    check cast[uint64](single.bufferItem(1).floatVal) ==
          cast[uint64](-0.0)
    let double = evalBuffer("($buffer F64 [0.1])")
    check double.bufferItem(0).floatVal == 0.1
    check evalBuffer("(var b ($buffer F32 1)) (b .set 0 0.1) " &
                     "(b .get 0)").floatVal == 0.10000000149011612

  test "invalid writes preserve the old value and remain recoverable":
    check evalBuffer("(var b ($buffer U8 [7])) " &
      "(try (b .set 0 256) catch TypeFault nil) (b .to_list)").print() == "[7]"
    check evalBuffer("(var b ($buffer F32 [7.0])) " &
      "(try (b .set 0 1e39) catch TypeFault nil) (b .to_list)").print() == "[7.0]"
    check evalBuffer("(var b ($buffer U16 [7])) " &
      "(try (b .set 0 -1) catch TypeFault nil) (b .to_list)").print() == "[7]"

  test "alias identity, negative indices, and missing reads are unchanged":
    check evalBuffer("(var b ($buffer I16 [1 2 3])) (let shared b) " &
      "(shared .set -1 9) [(same? b shared) (b .get 2) " &
      "($absent? (b .get 99)) ($absent? (b .get -99))]").print() ==
      "[true 9 true true]"

  test "bulk fill and copies preserve ranges and overlap in either direction":
    check evalBuffer("(var b ($buffer U8 [0 1 2 3 4 5])) " &
      "(b .copy_from b 0 4 2) (b .to_list)").print() == "[0 1 0 1 2 3]"
    check evalBuffer("(var b ($buffer U8 [0 1 2 3 4 5])) " &
      "(b .copy_from b 2 6 0) (b .to_list)").print() == "[2 3 4 5 4 5]"
    check evalBuffer("(var b ($buffer U16 7)) (b .fill 513 1 6) " &
      "(b .to_list)").print() == "[0 513 513 513 513 513 0]"
    check evalBuffer("(var b ($buffer F32 3)) (b .fill 0.1) " &
      "(b .get 2)").floatVal == 0.10000000149011612

  test "generic and arbitrary-precision buffers retain ordinary values":
    let strings = evalBuffer("($buffer Str [\"a\" \"b\"])")
    check strings.bufferStorageKind == bskValues
    check strings.bufferToItems[1].strVal == "b"
    let integers = evalBuffer("($buffer Int [18446744073709551616])")
    check integers.bufferStorageKind == bskValues
    check integers.bufferItem(0).print() == "18446744073709551616"
    check evalBuffer("(var b ($buffer [(fn [] 7)])) ((b .get 0))").print() == "7"

  test "different storage representations copy through checked values":
    check evalBuffer("(var source ($buffer U8 [1 2 255])) " &
      "(var target ($buffer U16 3)) (target .copy_from source) " &
      "(target .to_list)").print() == "[1 2 255]"
    check evalBuffer("(var source ($buffer F32 [0.1])) " &
      "(var target ($buffer (quote Any) [nil])) (target .copy_from source) " &
      "(target .get 0)").floatVal == 0.10000000149011612

  test "byte bridges use packed storage and round-trip binary and UTF-8":
    let bytes = evalBuffer("($binary/to_buffer ($binary/from_list [0 128 255]))")
    check bytes.bufferStorageKind == bskU8
    check bytes.bufferStorageBytes == 3
    check bytes.bufferByteString == "\x00\x80\xff"
    check evalBuffer("($binary/to_list " &
      "(($binary/to_buffer ($binary/from_list [0 128 255])) .to_bytes))").print() ==
      "[0 128 255]"
    let utf8 = evalBuffer("($str/to_utf8 \"aé界\")")
    check utf8.bufferStorageKind == bskU8
    check evalBuffer("($str/from_utf8 ($str/to_utf8 \"aé界\"))").strVal == "aé界"

  test "raw C ABI buffer construction uses the same checked representation":
    let buffer = newCheckedBuffer(newSym("C/UInt8"), @[newInt(1), newInt(255)])
    check buffer.bufferStorageKind == bskU8
    check buffer.bufferToItems[1].intVal == 255
    expect GeneError:
      discard setCheckedBufferItem(buffer, 1, newInt(256))
    check buffer.bufferItem(1).intVal == 255

  test "oversized lengths fail before allocating and wide misses stay missing":
    expect GeneError:
      discard newPackedBuffer(newSym("F64"), bskF64, high(int) div 8 + 1)
    let buffer = newPackedBuffer(newSym("U8"), bskU8, 1)
    check getCheckedBufferItem(buffer, high(int64)).kind == vkNil
    check getCheckedBufferItem(buffer, low(int64)).kind == vkNil

  test "little-endian packing agrees with scalar codecs and preserves bits":
    check evalBuffer("""
      (let data ($buffer F32 [-0.0 1.0 -2.5]))
      (== ($binary/pack_le data)
          ($binary/concat ($map data/.to_list $binary/put_f32)))""").print() == "true"
    check evalBuffer("""
      ($binary/to_list ($binary/pack_le ($buffer U32 [305419896 4294967295])))"""
      ).print() == "[120 86 52 18 255 255 255 255]"
    for kind in ["I8", "U8", "I16", "U16", "I32", "U32", "I64", "U64",
                 "F32", "F64", "C/Int8", "C/UInt8", "C/Float", "C/Double"]:
      check evalBuffer("(let raw ($binary/from_list [255 128 63 0 1 2 3 4])) " &
        "(let x ($binary/unpack_le " & kind & " raw)) " &
        "[(== ($binary/pack_le x) raw) " &
        "(($binary/unpack_le " & kind & " ($binary/from_list [])) .len)]"
        ).print() == "[true 0]"

  test "packed conversions own their storage and reject partial elements":
    check evalBuffer("""
      (let source ($buffer U16 [258 65535]))
      (let raw ($binary/pack_le source))
      (let copy ($binary/unpack_le C/UInt8 raw))
      (source .set 0 1)
      (copy .set 2 0)
      [($binary/to_list raw) copy/.to_list source/.to_list]"""
      ).print() == "[[2 1 255 255] [2 1 0 255] [1 65535]]"
    check evalBuffer("""
      [(try ($binary/unpack_le F32 ($binary/from_list [1 2 3])) catch DecodeError true)
       (try ($binary/unpack_le Int ($binary/from_list [])) catch TypeFault true)
       (try ($binary/pack_le ($buffer Int [0])) catch TypeFault true)]"""
      ).print() == "[true true true]"

  test "FFI staging isolates mutations until finalize, including negative I8":
    let signed = evalBuffer("($buffer C/Int8 [-128 -1 0 127])")
    var lease = ffiAotBufferLease("input", "(Buffer C/Int8)", signed)
    check lease.bytes == @[128'u8, 255, 0, 127]
    lease.bytes[0] = 255
    check signed.bufferItem(0).intVal == -128
    copyBackFfiBufferLease(lease)
    check signed.bufferItem(0).intVal == -1
    let empty = evalBuffer("($buffer C/UInt8 [])")
    let zero = ffiAotBufferLease("input", "(Buffer C/UInt8)", empty)
    check zero.length == 0
    copyBackFfiBufferLease(zero)
    expect GeneError:
      discard ffiAotBufferLease("input", "(Buffer C/UInt8)", signed)
    expect GeneError:
      discard ffiAotBufferLease("input", "(Buffer C/Float)", signed)

  test "a repeated dynamic argument aliases one native view and writes back once":
    proc mutate(a: pointer, an: csize_t, b: pointer, bn: csize_t,
                c: pointer, cn: csize_t, d: pointer, dn: csize_t): cint {.cdecl.} =
      if a != c or a != d or a == b or an != 1 or bn != 1 or cn != 1 or dn != 1:
        return -1
      cast[ptr byte](a)[] = 128
      cast[ptr byte](b)[] = 255
      return cint(cast[ptr byte](d)[])
    let address = cast[pointer](mutate)
    let library = newFfiLibrary(address, "test", nil)
    let typ = evalBuffer("(quote (Buffer C/UInt8))")
    let scope = newGlobalScope()
    scope.define("mutate", newFfiCallable("mutate", "mutate", address, library,
      @[typ, typ, typ, typ], newSym("C/Int")))
    check run(compileSource("""
      (let a ($buffer C/UInt8 [0]))
      (let b ($buffer C/UInt8 [0]))
      [(mutate a b a a) a/.to_list b/.to_list]"""), scope).print() ==
      "[128 [128] [255]]"
